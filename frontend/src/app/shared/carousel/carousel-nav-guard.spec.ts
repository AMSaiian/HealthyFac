import { Component, OutputEmitterRef } from '@angular/core';
import { TestBed } from '@angular/core/testing';
import { Carousel } from 'primeng/carousel';

import { CarouselNavGuard } from './carousel-nav-guard';

@Component({
  selector: 'hf-test-host',
  host: { class: 'contents' },
  imports: [CarouselNavGuard],
  providers: [{ provide: Carousel, useFactory: () => fakeCarousel }],
  template: '<div hfCarouselNavGuard></div>',
})
class TestHost {}

let fakeCarousel: { onPage: OutputEmitterRef<{ page: number }>; legacyOnAfterContentChecked: ReturnType<typeof vi.fn> };

describe('CarouselNavGuard', { tags: ['Platform'] }, () => {
  it('onPage_AfterAStep_SyncsTheShiftOfTheCarouselOnce', () => {
    const emitter = TestBed.runInInjectionContext(() => new OutputEmitterRef<{ page: number }>());
    fakeCarousel = { onPage: emitter, legacyOnAfterContentChecked: vi.fn() };
    TestBed.createComponent(TestHost).detectChanges();

    emitter.emit({ page: 0 });

    expect(fakeCarousel.legacyOnAfterContentChecked).toHaveBeenCalledTimes(1);
  });
});
