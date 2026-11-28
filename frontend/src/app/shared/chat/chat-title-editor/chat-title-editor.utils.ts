/** What the title editor does when the user ends the edit. */
export type RenameDecision = 'save' | 'cancel' | 'stay';

/** How an edit ended: Enter, Escape, or a blur of the field. */
export type ChatTitleEditEnd = 'enter' | 'escape' | 'blur';

/** How the user ended the edit: the Enter key, or a blur of the field. */
export type RenameTrigger = Exclude<ChatTitleEditEnd, 'escape'>;

/**
 * Decides the end of an inline rename. A valid and changed title saves. An unchanged title cancels, so no request
 * leaves. An invalid title stays open on Enter, so the user fixes it, and cancels on blur.
 * @param initial The title before the edit.
 * @param value The text of the field.
 * @param trigger How the edit ends.
 * @param isValid Tells whether the form schema accepts the value.
 */
export function renameDecision(
  initial: string,
  value: string,
  trigger: RenameTrigger,
  isValid: boolean,
): RenameDecision {
  if (!isValid) {
    return trigger === 'enter' ? 'stay' : 'cancel';
  }
  return value.trim() === initial ? 'cancel' : 'save';
}

/**
 * Tells whether a host gives the focus back to its control after the edit. A blur never does, because the user
 * has moved the focus on purpose, for example into the composer.
 * @param end How the edit ended.
 */
export function restoresFocus(end: ChatTitleEditEnd): boolean {
  return end !== 'blur';
}
