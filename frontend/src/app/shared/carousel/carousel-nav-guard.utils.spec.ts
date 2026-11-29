import { isNavButtonClick, isNavLocked } from './carousel-nav-guard.utils';

function buttonInside(buttonClass: string): HTMLElement {
  const button = document.createElement('button');
  button.className = buttonClass;
  const icon = document.createElement('span');
  button.appendChild(icon);
  return icon;
}

describe('isNavLocked', { tags: ['Platform'] }, () => {
  it('isNavLocked_WithoutAPassedClick_IsFalse', () => {
    expect(isNavLocked(null, 0)).toBe(false);
  });

  it.each([1000, 1149])('isNavLocked_Within150MsOfAPassedClick_IsTrue_at%i', (now) => {
    expect(isNavLocked(1000, now)).toBe(true);
  });

  it.each([1150, 2000])('isNavLocked_From150MsAfterAPassedClick_IsFalse_at%i', (now) => {
    expect(isNavLocked(1000, now)).toBe(false);
  });
});

describe('isNavButtonClick', { tags: ['Platform'] }, () => {
  it('isNavButtonClick_InsideANextButton_IsTrue', () => {
    expect(isNavButtonClick(buttonInside('p-carousel-next-button'))).toBe(true);
  });

  it('isNavButtonClick_InsideAPreviousButton_IsTrue', () => {
    expect(isNavButtonClick(buttonInside('p-carousel-prev-button'))).toBe(true);
  });

  it('isNavButtonClick_InsideADotButton_IsFalse', () => {
    expect(isNavButtonClick(buttonInside('p-carousel-indicator-button'))).toBe(false);
  });

  it('isNavButtonClick_WithNullTarget_IsFalse', () => {
    expect(isNavButtonClick(null)).toBe(false);
  });
});
