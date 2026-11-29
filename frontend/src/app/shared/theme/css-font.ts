/**
 * Reads the app font stack from the `--font-sans` token, so a canvas (a chart) draws its text in the font of the page.
 * @param document The document of the page.
 */
export function cssFontFamily(document: Document): string {
  const view = document.defaultView;
  if (view === null) {
    return '';
  }
  return view.getComputedStyle(document.documentElement).getPropertyValue('--font-sans').replace(/\s+/g, ' ').trim();
}
