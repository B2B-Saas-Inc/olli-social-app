// The popup's Reddit view: what was read from the post in front, which
// workspace and profile it belongs to, and adding it to Olli. Only the
// post's address is sent on opening, to ask whether it is already added; the
// rest waits for the button. The connect notice in index.html says so.

const reddit = { address: null, tabId: null, post: null, metrics: {}, workspaces: [], reading: true };

const NUMBERS = [
  ['views', 'Views'], ['upvotes', 'Upvotes'], ['upvote_ratio', 'Upvote ratio'], ['comments', 'Comments'],
  ['shares', 'Shares'], ['reposts', 'Reposts'], ['awards', 'Awards'],
];

const chosenWorkspace = () => reddit.workspaces.find(({ id }) => id === $('reddit-workspace').value);
const profileInput = (value) => document.querySelector(`input[name="reddit-profile"][value="${value}"]`);
const chosenProfile = () => document.querySelector('input[name="reddit-profile"]:checked').value;

function note(id, text) {
  $(id).textContent = text || '';
  $(id).hidden = !text;
}

function renderNumbers() {
  const rows = NUMBERS.filter(([key]) => reddit.metrics[key] !== undefined).map(([key, label]) => {
    const row = element('div');
    const value = reddit.metrics[key];
    row.append(element('dt', '', label), element('dd', '', key === 'upvote_ratio' ? `${value}%` : value.toLocaleString()));
    return row;
  });
  $('reddit-numbers').replaceChildren(...rows);
  $('reddit-numbers').hidden = !rows.length;
}

// The button and choices for the workspace in the list.
function renderChoice() {
  const workspace = chosenWorkspace();
  const existing = workspace.existing;
  const blocked = existing && !existing.can_update;
  const button = $('reddit-btn');

  // Company posts are an admin's to add. One already added keeps its profile
  // unless an admin changes it.
  profileInput('organization').disabled = !workspace.can_add_company;
  profileInput('personal').disabled = !workspace.can_add_company && existing?.author_type === 'organization';
  note('reddit-profile-note', workspace.can_add_company ? '' : `Only admins of ${workspace.name} can add company posts.`);

  $('reddit-amplify-row').hidden = !workspace.can_amplify || Boolean(existing?.amplified);
  let already = '';
  if (blocked) already = `${existing.owner || 'Someone else'} already added this post to ${workspace.name}. They or an admin can update it.`;
  else if (existing) already = `Already in ${workspace.name}. This updates the numbers shown above.`;
  note('reddit-existing', already);

  const empty = !reddit.reading && !NUMBERS.some(([key]) => reddit.metrics[key] !== undefined);
  button.disabled = reddit.reading || blocked || empty;
  if (reddit.reading) button.textContent = 'Reading Post Insights…';
  else button.textContent = existing ? 'Update numbers' : 'Add post to Olli';
}

// Another workspace starts from what it already has.
function chooseWorkspace() {
  const { existing } = chosenWorkspace();
  profileInput(existing?.author_type || 'personal').checked = true;
  $('reddit-amplify').checked = !existing;
  renderChoice();
}

function useInsights(result) {
  reddit.reading = false;
  reddit.metrics = OlliReddit.combine(reddit.post, result?.metrics || {});
  const read = Boolean(result?.ok);
  $('reddit-open').hidden = read;
  if (read) note('reddit-insights', '');
  else if (Object.keys(reddit.metrics).length) {
    note('reddit-insights', 'Post Insights could not be read, so views and shares are missing. Reddit shows them only to the person who posted.');
  } else note('reddit-insights', 'No numbers could be read for this post. Open its Post Insights, or reload the page and try again.');
  renderNumbers();
  renderChoice();
  announce(read ? 'Post Insights read.' : $('reddit-insights').textContent);
}

async function loadReddit() {
  const { address, tabId } = reddit;
  const insights = send({ type: 'OLLI_REDDIT_INSIGHTS', tabId, id: address.id });
  const [read, options] = await Promise.all([
    send({ type: 'OLLI_REDDIT_POST', tabId, id: address.id }),
    send({ type: 'OLLI_REDDIT_OPTIONS', url: address.url }),
  ]);
  if (!options.ok) {
    if (options.reason === 'invalid' || options.reason === 'missing') return showConnect(options.reason);
    $('reddit-state').textContent = 'Olli could not be reached. Close this window and try again.';
    return undefined;
  }

  reddit.post = read.post;
  reddit.workspaces = options.item.workspaces;
  reddit.metrics = OlliReddit.combine(reddit.post, {});
  $('reddit-source').textContent = [reddit.post?.community, reddit.post?.author && `u/${reddit.post.author}`].filter(Boolean).join(' · ') || 'Reddit';
  $('reddit-title').textContent = reddit.post?.title || address.url;
  $('reddit-workspace').replaceChildren(...reddit.workspaces.map(({ id, name, current }) => {
    const option = element('option', '', name);
    option.value = id;
    option.selected = current;
    return option;
  }));
  renderNumbers();
  note('reddit-insights', '');
  chooseWorkspace();
  $('reddit-state').hidden = true;
  $('reddit-form').hidden = false;
  useInsights(await insights);
  return undefined;
}

// Called by popup.js once connected. True when the tab in front is a post.
function startReddit(status, active) {
  const address = OlliReddit.detect(active.tab?.url);
  $('tab-reddit').hidden = !address;
  if (!address) return false;
  Object.assign(reddit, { address, tabId: active.tab.id });
  loadReddit();
  return true;
}

$('reddit-workspace').addEventListener('change', chooseWorkspace);

$('reddit-open').addEventListener('click', async () => {
  reddit.reading = true;
  $('reddit-open').hidden = true;
  note('reddit-insights', 'Opening Post Insights…');
  renderChoice();
  useInsights(await send({ type: 'OLLI_REDDIT_OPEN_INSIGHTS', tabId: reddit.tabId, id: reddit.address.id }));
});

$('reddit-form').addEventListener('submit', async (event) => {
  event.preventDefault();
  const button = $('reddit-btn');
  const workspace = chosenWorkspace();
  button.disabled = true;
  button.textContent = 'Saving…';
  const result = await send({
    type: 'OLLI_REDDIT_ADD',
    body: OlliReddit.postBody({
      address: reddit.address, post: reddit.post, metrics: reddit.metrics, workspaceId: workspace.id, authorType: chosenProfile(),
      amplify: !$('reddit-amplify-row').hidden && $('reddit-amplify').checked,
    }),
  });
  if (result.reason === 'invalid' || result.reason === 'missing') return showConnect(result.reason);
  showResult(OlliReddit.resultMessage(result, workspace.name), 'reddit');
  if (result.ok) {
    button.textContent = 'Done';
    $('reddit-form').querySelectorAll('input, select, button').forEach((control) => { control.disabled = true; });
  } else renderChoice();
  return undefined;
});
