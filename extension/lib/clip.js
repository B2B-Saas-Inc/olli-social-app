// Clipping to the Olli Feed (spec 14.2): the context-menu entries, what a clip
// sends, and what the person is told afterwards. Imported by background.js
// (globalThis.OlliClip) and required by test/clip.test.js.
//
// readPage and showToast run inside the clipped page through
// chrome.scripting.executeScript, so they may use nothing outside themselves.

(function (root) {
  'use strict';

  const QUOTE_LIMIT = 500; // FeedItem::QUOTE_LIMIT
  const NOTE_LIMIT = 140; // FeedItem::NOTE_LIMIT

  const MENU = [
    { id: 'olli-clip-page', title: 'Clip this page to Olli', contexts: ['page'], entry: 'page' },
    { id: 'olli-clip-selection', title: 'Clip selection to Olli', contexts: ['selection'], entry: 'selection' },
    { id: 'olli-clip-image', title: 'Clip image to Olli', contexts: ['image'], entry: 'image' },
  ];

  const isWebAddress = (url) => /^https?:\/\/[^\s]+$/i.test(String(url || ''));

  // Reads the address, title, preview tags and selection of the page it runs in.
  function readPage() {
    const meta = (names) => {
      for (const name of names) {
        const tag = document.querySelector(`meta[property="${name}"], meta[name="${name}"]`);
        const value = tag && tag.getAttribute('content');
        if (value && value.trim()) return value.trim();
      }
      return null;
    };
    const canonical = document.querySelector('link[rel="canonical"]');
    const selection = window.getSelection ? String(window.getSelection()) : '';
    return {
      url: location.href,
      title: meta(['og:title', 'twitter:title']) || document.title || null,
      description: meta(['og:description', 'twitter:description', 'description']),
      site_name: meta(['og:site_name', 'application-name']),
      image_url: meta(['og:image:secure_url', 'og:image', 'og:image:url', 'twitter:image', 'twitter:image:src']),
      canonical_url: canonical ? canonical.href : null,
      selection: selection.replace(/\s+/g, ' ').trim().slice(0, 2000) || null,
    };
  }

  const clean = (text, limit) => {
    const value = String(text || '').replace(/\s+/g, ' ').trim();
    return value ? value.slice(0, limit) : null;
  };

  // The body of POST /v1/extension/clips. entry: popup, page, selection,
  // image or shortcut. page: what readPage found (null when the page could not
  // be read, as on the Web Store). info: the context-menu click. quote: the
  // popup's choice; undefined means "use the selection".
  function clipBody({ entry, page = null, tab = {}, info = {}, note, quote }) {
    const url = (page && page.url) || info.pageUrl || tab.url || '';
    const body = { url, entry };

    let passage = quote;
    if (passage === undefined) {
      if (entry === 'selection') passage = info.selectionText || (page && page.selection);
      else if (entry === 'popup' || entry === 'shortcut') passage = page && page.selection;
    }
    const cleanQuote = clean(passage, QUOTE_LIMIT);
    if (cleanQuote) body.quote = cleanQuote;

    const cleanNote = clean(note, NOTE_LIMIT);
    if (cleanNote) body.note = cleanNote;

    if (entry === 'image' && isWebAddress(info.srcUrl)) body.image_url = info.srcUrl;

    const metadata = {};
    const source = page || { title: tab.title };
    for (const key of ['title', 'description', 'site_name', 'image_url', 'canonical_url']) {
      if (source[key]) metadata[key] = source[key];
    }
    if (Object.keys(metadata).length) body.page_metadata = metadata;
    return body;
  }

  // What to say after a clip, from what background.js got back:
  // { ok: true, item } or { ok: false, reason | status, code, message, details }.
  function resultMessage(result, appUrl) {
    const settings = `${appUrl}/settings?tab=integrations`;
    if (result.ok) {
      const approved = result.item.status === 'approved';
      let text = approved ? 'Clipped. It is in the feed.' : 'Clipped and sent to an admin for approval.';
      if (result.item.merged) text = 'Already waiting for approval. Your clip was added to it.';
      return { tone: result.item.merged ? 'neutral' : 'positive', text, link: result.item.app_url, linkText: 'Open in Olli' };
    }
    if (result.reason === 'missing' || result.reason === 'invalid') {
      return { tone: 'warning', text: 'Connect your workspace to clip.', link: settings, linkText: 'Get a token' };
    }
    if (result.reason === 'unclippable') {
      return { tone: 'warning', text: 'This page cannot be clipped. Clip a web page whose address starts with http or https.' };
    }
    if (result.reason === 'offline') return { tone: 'negative', text: 'Olli could not be reached. Try again.' };
    if (result.status === 409) {
      return { tone: 'neutral', text: 'Already in the feed.', link: result.details && result.details.app_url, linkText: 'Open it in Olli' };
    }
    if (result.code === 'module_disabled') return { tone: 'warning', text: 'The Feed is not turned on for your workspace.' };
    if (result.status === 429) return { tone: 'warning', text: 'That is a lot of clips at once. Wait a minute and try again.' };
    return { tone: 'negative', text: result.message || 'That clip did not work. Try again.' };
  }

  // A small confirmation in the corner of the page, for clips made from the
  // menu or the shortcut. Shadow DOM keeps the page's styles out.
  function showToast(message) {
    const id = 'olli-clip-toast';
    const old = document.getElementById(id);
    if (old) old.remove();

    // Token values (olli-social-design): surface-raised, text-primary,
    // text-secondary, border-edge, shadow-popup, the status icons and the link.
    const tone = ['positive', 'warning', 'negative'].includes(message.tone) ? message.tone : 'neutral';
    const host = document.createElement('div');
    host.id = id;
    host.style.cssText = 'all: initial; position: fixed; z-index: 2147483647; right: 16px; bottom: 16px;';
    const shadow = host.attachShadow({ mode: 'closed' });
    const style = document.createElement('style');
    style.textContent = `
      .toast { box-sizing: border-box; display: flex; gap: 12px; align-items: flex-start; max-width: 360px;
        padding: 12px 12px 12px 16px; border-radius: 12px; border: 1px solid rgba(31, 0, 96, 0.1);
        background: #ffffff; color: #1b1b1b; box-shadow: 0px 10px 30px rgba(31, 0, 96, 0.08);
        font: 400 14px/1.4 system-ui, -apple-system, "Segoe UI", sans-serif; }
      .mark { flex: none; width: 8px; height: 8px; margin-top: 6px; border-radius: 9999px; background: #420ab2; }
      .positive .mark { background: #047857; }
      .warning .mark { background: #b45309; }
      .negative .mark { background: #ba1a1a; }
      .body { flex: 1; }
      .label { font-weight: 600; margin: 0 0 2px; }
      a { color: #420ab2; font-weight: 500; }
      button { all: unset; cursor: pointer; padding: 0 4px; border-radius: 4px; color: #484554; font-size: 16px; line-height: 1; }
      a:focus-visible, button:focus-visible { outline: 2px solid #420ab2; outline-offset: 2px; }
`;
    const box = document.createElement('div');
    box.className = `toast ${tone}`;
    box.setAttribute('role', 'status');
    const mark = document.createElement('span');
    mark.className = 'mark';
    mark.setAttribute('aria-hidden', 'true');
    const body = document.createElement('div');
    body.className = 'body';
    const label = document.createElement('p');
    label.className = 'label';
    label.textContent = 'Olli';
    const text = document.createElement('div');
    text.textContent = message.text;
    body.append(label, text);
    if (message.link) {
      const link = document.createElement('a');
      link.href = message.link;
      link.target = '_blank';
      link.rel = 'noopener noreferrer';
      link.textContent = message.linkText || 'Open in Olli';
      body.append(link);
    }
    const close = document.createElement('button');
    close.type = 'button';
    close.setAttribute('aria-label', 'Close');
    close.textContent = '×';
    close.addEventListener('click', () => host.remove());
    box.append(mark, body, close);
    shadow.append(style, box);
    document.documentElement.append(host);
    setTimeout(() => host.remove(), 8000);
  }

  const api = { MENU, QUOTE_LIMIT, NOTE_LIMIT, isWebAddress, readPage, clipBody, resultMessage, showToast };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.OlliClip = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
