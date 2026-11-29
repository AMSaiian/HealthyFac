import { cssFontFamily } from '@shared/theme/css-font';

describe('cssFontFamily', { tags: ['Platform'] }, () => {
  afterEach(() => {
    document.documentElement.style.removeProperty('--font-sans');
  });

  it('cssFontFamily_WithTheTokenOnTheRoot_ReturnsTheTrimmedValue', () => {
    document.documentElement.style.setProperty('--font-sans', "  'Oxygen', sans-serif  ");

    expect(cssFontFamily(document)).toBe("'Oxygen', sans-serif");
  });

  it('cssFontFamily_WithLineBreaksInTheToken_CollapsesThem', () => {
    document.documentElement.style.setProperty('--font-sans', "'Oxygen',\n      ui-sans-serif,\n      sans-serif");

    expect(cssFontFamily(document)).toBe("'Oxygen', ui-sans-serif, sans-serif");
  });

  it('cssFontFamily_WithoutAView_ReturnsAnEmptyString', () => {
    const detached = document.implementation.createHTMLDocument('detached');

    expect(cssFontFamily(detached)).toBe('');
  });
});
