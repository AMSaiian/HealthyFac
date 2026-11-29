/** The PrimeNG 22 classes of the previous and the next arrow of a carousel (`CarouselClasses`). */
export const CAROUSEL_NAV_BUTTON_SELECTOR = '.p-carousel-prev-button, .p-carousel-next-button';

/** How long after a passed arrow click the next arrow click is ignored, in milliseconds. */
export const CAROUSEL_NAV_LOCK_MS = 150;

/** Tells whether a click target is inside the previous or the next arrow of a carousel. */
export function isNavButtonClick(target: EventTarget | null): boolean {
  return target instanceof Element && target.closest(CAROUSEL_NAV_BUTTON_SELECTOR) !== null;
}

/** Tells whether an arrow click is too close to the last passed arrow click (`lastPassedAt`, `now` in ms). */
export function isNavLocked(lastPassedAt: number | null, now: number): boolean {
  return lastPassedAt !== null && now - lastPassedAt < CAROUSEL_NAV_LOCK_MS;
}
