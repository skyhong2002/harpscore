// Shared list filtering for the rule index and the score catalogue. Pages call
// normalizeSearch() at build time for data-search and filterList() in the browser.

/**
 * Fold width, case, Latin accents and curly quotes, so "Ｊ０８ａ" finds J08a and "Saens" finds Saëns.
 * 插件 (handbook) and 外掛 (site) are the same word for "plugin", so either one finds both.
 */
export function normalizeSearch(text: string): string {
  return text
    .normalize('NFKD')
    .replace(/(\p{Script=Latin})\p{M}+/gu, '$1')
    .normalize('NFKC')
    .replace(/[‘’]/g, "'")
    .replaceAll('插件', '外掛')
    .toLowerCase();
}

interface FilterOptions {
  /** Holds an input named "q" and any number of selects. Names double as URL parameters. */
  form: HTMLFormElement;
  /** Elements with a normalized data-search attribute. */
  items: HTMLElement[];
  /** The NoResults block, shown when nothing matches. */
  empty: HTMLElement;
  /** Extra condition for an item whose text matches. Gets the control values by name and the normalized search terms. */
  accepts?: (item: HTMLElement, values: Record<string, string>, terms: string[]) => boolean;
  /** Runs after every change, once the items have been shown or hidden. */
  update: (state: { shown: number; active: boolean; query: string; values: Record<string, string> }) => void;
}

export function filterList({ form, items, empty, accepts = () => true, update }: FilterOptions) {
  const input = form.elements.namedItem('q') as HTMLInputElement;
  const selects = [...form.querySelectorAll('select')];
  const controls = [input, ...selects];
  const clearButton = form.querySelector<HTMLElement>('[data-clear-filter]')!;
  const clearQuery = empty.querySelector<HTMLElement>('[data-clear-query]');
  const hints = [...empty.querySelectorAll<HTMLElement>('[data-hint]')];
  let pending: ReturnType<typeof setTimeout> | undefined;

  function apply() {
    const values = Object.fromEntries(controls.map((control) => [control.name, control.value.trim()]));
    const query = normalizeSearch(values.q);
    const terms = query.split(/\s+/).filter(Boolean);
    const active = Object.values(values).some(Boolean);
    let found = 0;
    let shown = 0;
    for (const item of items) {
      const matches = terms.every((term) => item.dataset.search!.includes(term));
      item.hidden = !(matches && accepts(item, values, terms));
      if (matches) found++;
      if (!item.hidden) shown++;
    }
    // The empty state has its own clear button.
    clearButton.hidden = !active || !shown;
    empty.hidden = shown > 0;
    if (!shown) explain(terms, found > 0);
    update({ shown, active, query, values });
  }

  /** Suggest only what can help with the conditions in use. */
  function explain(terms: string[], found: boolean) {
    // Text that matches without the selects was ruled out by them.
    const reason = found ? 'selected' : terms.length > 1 ? 'keywords' : 'default';
    const hint = hints.find((element) => element.dataset.hint === reason) ?? hints[0];
    for (const element of hints) element.hidden = element !== hint;
    if (clearQuery) clearQuery.hidden = !(terms.length && selects.some((select) => select.value));
  }

  function writeURL() {
    clearTimeout(pending);
    const url = new URL(location.href);
    for (const { name, value } of controls) {
      if (value.trim()) url.searchParams.set(name, value.trim());
      else url.searchParams.delete(name);
    }
    if (url.href !== location.href) history.replaceState(history.state, '', url);
  }

  function readURL() {
    clearTimeout(pending);
    const params = new URLSearchParams(location.search);
    for (const control of controls) {
      control.value = params.get(control.name) ?? '';
      // An unknown option in a hand-edited URL means "no filter".
      if (control instanceof HTMLSelectElement && control.selectedIndex < 0) control.value = '';
    }
    apply();
  }

  function clear(targets: typeof controls) {
    for (const control of targets) control.value = '';
    apply();
    writeURL();
    input.focus();
  }

  input.addEventListener('input', (event) => {
    // Half-typed Zhuyin or Pinyin would flash an empty result.
    if ((event as InputEvent).isComposing) return;
    apply();
    // Browsers rate-limit replaceState, so wait for a pause in typing.
    clearTimeout(pending);
    pending = setTimeout(writeURL, 250);
  });
  input.addEventListener('compositionend', () => { apply(); writeURL(); });
  input.addEventListener('keydown', (event) => {
    if (event.key !== 'Escape' || event.isComposing || !input.value) return;
    event.preventDefault();
    clear([input]);
  });
  // Also fires when the search field loses focus, before a link click navigates away.
  form.addEventListener('change', () => { apply(); writeURL(); });
  form.addEventListener('submit', (event) => {
    event.preventDefault();
    apply();
    writeURL();
    // Put the on-screen keyboard away so the results are visible.
    if (matchMedia('(pointer: coarse)').matches) input.blur();
  });
  for (const button of [clearButton, empty.querySelector('[data-clear-filter]')!]) button.addEventListener('click', () => clear(controls));
  clearQuery?.addEventListener('click', () => clear([input]));
  addEventListener('popstate', readURL);
  readURL();
}
