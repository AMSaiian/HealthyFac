import { DestroyRef, Directive, ElementRef, inject } from '@angular/core';

import { Carousel } from 'primeng/carousel';

import { isNavButtonClick, isNavLocked } from './carousel-nav-guard.utils';

/**
 * Ignores an arrow click of the PrimeNG carousel that follows a passed arrow click within a short lock. In the
 * circular mode of PrimeNG 22.1.4, a second click during the wrap slide steps again and leaves the carousel blank. The
 * 2 clicks of a double click come before `transitionrun`, so the guard cannot wait for the slide. Known limit: 2 arrow
 * clicks more than the lock apart during a wrap slide still reach PrimeNG. The directive also syncs the shift of the
 * carousel after each step: PrimeNG 22.1.4 runs its sync (`legacyOnAfterContentChecked`) once after the first render
 * only, so after a wrap to the first page the shift stays on the cloned items, which the end of the slide hides, and
 * the view stays blank until the next step. The directive listens on the host element only, and it keeps no view
 * state.
 */
@Directive({ selector: '[hfCarouselNavGuard]' })
export class CarouselNavGuard {
  constructor() {
    const host = inject<ElementRef<HTMLElement>>(ElementRef).nativeElement;
    const carousel = inject(Carousel);
    carousel.onPage.subscribe(() => {
      carousel.legacyOnAfterContentChecked();
    });
    let lastPassedAt: number | null = null;
    const onClick = (event: Event): void => {
      if (!isNavButtonClick(event.target)) {
        return;
      }
      const now = performance.now();
      if (isNavLocked(lastPassedAt, now)) {
        event.stopImmediatePropagation();
        event.preventDefault();
        return;
      }
      lastPassedAt = now;
    };
    host.addEventListener('click', onClick, { capture: true });
    inject(DestroyRef).onDestroy(() => {
      host.removeEventListener('click', onClick, { capture: true });
    });
  }
}
