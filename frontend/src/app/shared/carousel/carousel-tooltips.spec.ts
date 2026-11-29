import { carouselPassThrough } from './carousel-tooltips';

describe('carouselPassThrough', { tags: ['Platform'] }, () => {
  it('carouselPassThrough_WithAMissingLabel_UsesTheKeyAsTheTitle', () => {
    const passThrough = carouselPassThrough({ 'ACTIONS.TOOLTIPS.NEXT_PAGE': 'Next' });

    expect(passThrough.pcPrevButton).toEqual({ root: { title: 'ACTIONS.TOOLTIPS.PREVIOUS_PAGE' } });
    expect(passThrough.pcNextButton).toEqual({ root: { title: 'Next' } });
  });
});
