import { renameDecision, restoresFocus } from '@shared/chat/chat-title-editor/chat-title-editor.utils';

describe('renameDecision', { tags: ['Chat'] }, () => {
  it('renameDecision_WithAValidChangedTitleOnEnter_Saves', () => {
    expect(renameDecision('Old', 'New', 'enter', true)).toBe('save');
  });

  it('renameDecision_WithAValidChangedTitleOnBlur_Saves', () => {
    expect(renameDecision('Old', 'New', 'blur', true)).toBe('save');
  });

  it('renameDecision_WithAnUnchangedTitle_Cancels', () => {
    expect(renameDecision('Old', 'Old', 'enter', true)).toBe('cancel');
  });

  it('renameDecision_WithSpacesAroundTheOldTitle_Cancels', () => {
    expect(renameDecision('Old', '  Old  ', 'blur', true)).toBe('cancel');
  });

  it('renameDecision_WithAnInvalidTitleOnEnter_Stays', () => {
    expect(renameDecision('Old', '', 'enter', false)).toBe('stay');
  });

  it('renameDecision_WithAnInvalidTitleOnBlur_Cancels', () => {
    expect(renameDecision('Old', '', 'blur', false)).toBe('cancel');
  });
});

describe('restoresFocus', { tags: ['Chat'] }, () => {
  it.each(['enter', 'escape'] as const)('restoresFocus_AfterEnterOrEscape_ReturnsTrue (%s)', (end) => {
    expect(restoresFocus(end)).toBe(true);
  });

  it('restoresFocus_AfterABlur_ReturnsFalse', () => {
    expect(restoresFocus('blur')).toBe(false);
  });
});
