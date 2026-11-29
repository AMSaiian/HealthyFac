import { Component, computed, inject } from '@angular/core';
import { toSignal } from '@angular/core/rxjs-interop';
import { TranslatePipe, TranslateService } from '@ngx-translate/core';
import { Carousel } from 'primeng/carousel';
import { Skeleton } from 'primeng/skeleton';

import { HOME_CAROUSEL } from '@home/home.store.utils';
import { HomeStore } from '@home/home.store';
import { CarouselNavGuard } from '@shared/carousel/carousel-nav-guard';
import { CAROUSEL_TOOLTIP_KEYS, carouselPassThrough } from '@shared/carousel/carousel-tooltips';
import { delayedLoading } from '@shared/loading/delayed-loading';
import { EmptyState } from '@shared/loading/empty-state/empty-state';

import { HomeCard } from './home-card/home-card';

const SKELETON_SLOTS: readonly number[] = Array.from({ length: HOME_CAROUSEL.numVisible }, (_, index) => index);

@Component({
  imports: [Carousel, CarouselNavGuard, Skeleton, EmptyState, HomeCard, TranslatePipe],
  host: { class: 'flex min-h-0 min-w-0 flex-1 flex-col p-4' },
  selector: 'hf-welcome-page',
  templateUrl: './welcome-page.html',
})
export class WelcomePage {
  protected readonly store = inject(HomeStore);
  protected readonly carousel = HOME_CAROUSEL;
  protected readonly skeletonSlots = SKELETON_SLOTS;
  protected readonly isLoading = delayedLoading(this.store.isFirstLoad);
  private readonly _labels = toSignal(inject(TranslateService).stream([...CAROUSEL_TOOLTIP_KEYS]), {
    initialValue: {} as Record<string, string>,
  });
  protected readonly carouselPt = computed(() => carouselPassThrough(this._labels()));
  protected readonly showEmpty = computed(() => !this.isLoading() && this.store.isEmpty());
}
