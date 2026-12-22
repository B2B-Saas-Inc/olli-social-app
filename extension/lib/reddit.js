// Adding a Reddit post to Olli: which addresses are posts, what is read from
// the post and from its Post Insights page, and what is sent. Imported by
// background.js and the popup (globalThis.OlliReddit) and required by
// test/reddit.test.js.
//
// readPost and readInsights run inside the Reddit tab through
// chrome.scripting.executeScript, so they may use nothing outside themselves.
// The person has just opened the popup there, and the pages are read with
// their own Reddit session; nothing on Reddit is changed.

(function (root) {
  'use strict';

  const POST = /^\/(?:(r|user)\/([A-Za-z0-9_-]+)\/)?comments\/([a-z0-9]+)(?:\/|$)/;
  const INSIGHTS = /^\/poststats\/([a-z0-9]+)(?:\/|$)/;
  const HOSTS = ['reddit.com', 'www.reddit.com', 'old.reddit.com', 'new.reddit.com', 'sh.reddit.com'];

  // { id, kind: 'post' | 'insights', url } or null when it is not a Reddit post.
  function detect(address) {
    let url;
    try { url = new URL(address); } catch (_) { return null; }
    if (url.protocol !== 'https:' || !HOSTS.includes(url.hostname)) return null;
    const post = url.pathname.match(POST);
    if (post) return { id: post[3], kind: 'post', url: `https://www.reddit.com${url.pathname}` };
    const insights = url.pathname.match(INSIGHTS);
    return insights && { id: insights[1], kind: 'insights', url: `https://www.reddit.com/comments/${insights[1]}/` };
  }

  const insightsUrl = (id) => `https://www.reddit.com/poststats/${id}/`;

  // The post as its own page shows it. On the insights page, the post's page is
  // fetched from Reddit first.
  async function readPost(id) {
    let doc = document;
    if (!location.pathname.includes(`/comments/${id}`)) {
      const response = await fetch(`/comments/${id}/`, { credentials: 'same-origin' });
      if (!response.ok) return null;
      doc = new DOMParser().parseFromString(await response.text(), 'text/html');
    }
    const post = doc.querySelector(`shreddit-post[id="t3_${id}"]`) || doc.querySelector('shreddit-post');
    const attribute = (name) => (post && post.getAttribute(name)) || null;
    const meta = (name) => {
      const tag = doc.querySelector(`meta[property="${name}"]`);
      return (tag && tag.getAttribute('content')) || null;
    };
    const redditImage = (address) => {
      try { return /(^|\.)redd\.it$/.test(new URL(address).hostname) ? address : null; } catch (_) { return null; }
    };
    const link = attribute('content-href');
    const picture = post && [...post.querySelectorAll('img')].map((image) => image.getAttribute('src'))
      .find((source) => /^https:\/\/(preview|i)\.redd\.it\//.test(source || ''));
    const text = post && post.querySelector('[slot="text-body"]');
    const permalink = attribute('permalink');
    return {
      url: permalink ? new URL(permalink, 'https://www.reddit.com').href : null,
      title: attribute('post-title') || meta('og:title') || doc.title || null,
      body: (text && text.textContent.replace(/[ \t]+/g, ' ').replace(/\s*\n\s*/g, '\n').trim().slice(0, 9000)) || null,
      author: attribute('author'),
      community: attribute('subreddit-prefixed-name'),
      published_at: attribute('created-timestamp'),
      upvotes: attribute('score'),
      comments: attribute('comment-count'),
      image_url: (/\.(jpe?g|png|webp)($|\?)/i.test(link || '') && redditImage(link)) || picture || redditImage(meta('og:image')),
    };
  }

  // The visible text of the Post Insights page, in reading order, as
  // [{ text, number }]. number is the exact figure where Reddit keeps one
  // behind a shortened "18K". From the post's page, insights load in a frame the
  // person does not see, which is removed again.
  async function readInsights(id, timeout) {
    const path = `/poststats/${id}`;
    const here = location.pathname.startsWith(path);
    let frame = null;

    const collect = (doc) => {
      const tokens = [];
      const walk = (node) => {
        if (node.nodeType === Node.TEXT_NODE) {
          const text = node.nodeValue.replace(/\s+/g, ' ').trim();
          if (text) tokens.push({ text });
          return;
        }
        if (node.nodeType !== Node.ELEMENT_NODE) return;
        if (/^(script|style|noscript|template|svg)$/i.test(node.tagName)) return;
        const number = node.getAttribute('number');
        if (number && /^\d+$/.test(number)) {
          tokens.push({ text: node.textContent.trim() || number, number: Number(number) });
          return;
        }
        // Follow the page as drawn: a component's own tree, with what is slotted into it.
        const slotted = node.tagName === 'SLOT' ? node.assignedNodes({ flatten: true }) : [];
        const children = slotted.length ? slotted : (node.shadowRoot || node).childNodes;
        children.forEach(walk);
      };
      if (doc && doc.body) walk(doc.body);
      return tokens;
    };
    const ready = (tokens) => ['views', 'upvotes', 'shares'].every((label) => {
      const at = tokens.findIndex(({ text }) => text.toLowerCase() === label);
      return at >= 0 && tokens.slice(at + 1, at + 4).some(({ text }) => /^\d/.test(text));
    });

    try {
      if (!here) {
        frame = document.createElement('iframe');
        frame.setAttribute('aria-hidden', 'true');
        frame.tabIndex = -1;
        // Reddit loads a section once it is on screen, so the whole page is
        // scaled to fit in the window, unseen.
        const scale = Math.min(window.innerWidth / 1000, window.innerHeight / 4000);
        frame.style.cssText = `position:fixed;left:0;top:0;width:1000px;height:4000px;border:0;opacity:0;pointer-events:none;transform-origin:0 0;transform:scale(${scale});`;
        frame.src = `${path}/`;
        document.documentElement.append(frame);
      }
      const until = Date.now() + timeout;
      let tokens = [];
      let settled = -1;
      while (Date.now() < until) {
        await new Promise((resolve) => { setTimeout(resolve, 300); });
        let doc = document;
        if (frame) {
          try { doc = frame.contentDocument; } catch (_) { return []; }
          if (!doc) return []; // Reddit refused the frame.
          if (doc.URL === 'about:blank') continue;
          if (!new URL(doc.URL).pathname.startsWith(path)) return []; // Sent elsewhere: not this person's post.
        }
        tokens = collect(doc);
        if (ready(tokens)) {
          if (tokens.length === settled) return tokens;
          settled = tokens.length;
        }
      }
      return tokens;
    } finally {
      if (frame) frame.remove();
    }
  }

  // "242", "18K", "1.2M", "1,234" => a whole number, or null.
  function parseCount(text) {
    const match = String(text || '').trim().match(/^(\d{1,3}(?:,\d{3})+|\d+(?:\.\d+)?)\s*([KMB])?$/i);
    if (!match) return null;
    const scale = { k: 1e3, m: 1e6, b: 1e9 }[(match[2] || '').toLowerCase()] || 1;
    return Math.round(Number(match[1].replace(/,/g, '')) * scale);
  }

  const LABELS = {
    views: 'views', upvotes: 'upvotes', 'upvote ratio': 'upvote_ratio', comments: 'comments',
    shares: 'shares', reposts: 'reposts', awards: 'awards',
  };
  const HEADINGS = [...Object.keys(LABELS), 'reach', 'engagement', 'top countries by views', 'views for the first 48 hours', 'top comments',
    'view award details', 'contribute to similar communities'];
  const isHeading = (text) => HEADINGS.includes(text.toLowerCase());

  // Post Insights' numbers, found by their labels. Each label counts once, the
  // first time, so votes on the comments listed further down are never taken
  // for the post's. "+534" beside a number is its change today, not a total.
  function parseInsights(tokens) {
    const metrics = {};
    const list = tokens || [];
    const start = Math.max(0, list.findIndex(({ text }) => /^post insights$/i.test(text)));
    for (let i = start; i < list.length; i += 1) {
      const key = LABELS[list[i].text.toLowerCase()];
      if (!key || metrics[key] !== undefined) continue;
      for (let j = i + 1; j < Math.min(i + 5, list.length) && !isHeading(list[j].text); j += 1) {
        const { text, number } = list[j];
        if (/^[+\-−]/.test(text)) continue;
        const unit = /^[KMB]$/i.test(list[j + 1]?.text || '') ? list[j + 1].text : '';
        const value = number ?? parseCount((key === 'upvote_ratio' ? text.replace(/\s*%$/, '') : text) + unit);
        if (value !== null) {
          metrics[key] = value;
          break;
        }
      }
    }

    const at = list.findIndex(({ text }) => /^top countries by views$/i.test(text));
    const countries = [];
    let name = null;
    for (let i = at + 1; at >= 0 && i < list.length && !isHeading(list[i].text); i += 1) {
      const percent = list[i].text.match(/^(\d{1,3}(?:\.\d+)?)\s*%?$/);
      if (!percent) {
        if (list[i].text !== '%') name = list[i].text;
      } else if (name) {
        if (!/^other$/i.test(name)) countries.push({ name, percent: Number(percent[1]) });
        name = null;
      }
    }
    if (countries.length) metrics.top_countries = countries.slice(0, 10);
    return metrics;
  }

  // Insights first; the post's own page fills in what they leave out.
  function combine(post, insights) {
    const metrics = { ...insights };
    for (const key of ['upvotes', 'comments']) {
      const shown = parseCount(post && post[key]);
      if (metrics[key] === undefined && shown !== null) metrics[key] = shown;
    }
    return metrics;
  }

  // The body of POST /v1/extension/reddit_posts.
  function postBody({ address, post, metrics, workspaceId, authorType, amplify }) {
    const body = {
      url: (post && post.url && detect(post.url)?.id === address.id && post.url) || address.url,
      workspace_id: workspaceId, author_type: authorType, amplify: Boolean(amplify), metrics,
    };
    for (const key of ['title', 'body', 'published_at', 'image_url']) {
      if (post && post[key]) body[key] = post[key];
    }
    return body;
  }

  // What to say afterwards, from what background.js got back.
  function resultMessage(result, workspaceName) {
    if (result.ok) {
      const { created, feed_status: feed, amplified, app_url: link } = result.item;
      if (!created) return { tone: 'positive', text: `Numbers updated in ${workspaceName}.`, link, linkText: 'Open analytics' };
      const places = ['It is in analytics'];
      if (feed === 'approved') places.push('in the Feed');
      if (amplified) places.push('out for amplification');
      const last = places.pop();
      let text = `Added to ${workspaceName}. ${places.length ? `${places.join(', ')} and ${last}` : last}.`;
      if (feed === 'pending') text += ' An admin reviews it before it shows in the Feed.';
      return { tone: 'positive', text, link, linkText: 'Open analytics' };
    }
    if (result.reason === 'missing' || result.reason === 'invalid') return { tone: 'warning', text: 'Connect your workspace to add posts.' };
    if (result.reason === 'offline') return { tone: 'negative', text: 'Olli could not be reached. Try again.' };
    if (result.status === 429) return { tone: 'warning', text: 'That is a lot of posts at once. Wait a minute and try again.' };
    return { tone: 'negative', text: result.message || 'That post could not be added. Try again.' };
  }

  const api = { detect, insightsUrl, readPost, readInsights, parseCount, parseInsights, combine, postBody, resultMessage };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.OlliReddit = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
