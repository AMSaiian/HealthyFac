import { type infer as Infer, maxLength, minLength, object, string, trim } from 'zod/mini';

import { CHAT_TITLE_MAX_LENGTH } from '@shared/chat/chat-limits';

export const CHAT_TITLE_REQUIRED_ERROR_KEY = 'CHAT.RENAME.ERRORS.REQUIRED';
export const CHAT_TITLE_TOO_LONG_ERROR_KEY = 'CHAT.RENAME.ERRORS.TOO_LONG';

/** The rename form: one title of 1 to 80 characters after the trim. The messages are translation keys. */
export const chatTitleEditorFormSchema = object({
  title: string().check(
    trim(),
    minLength(1, CHAT_TITLE_REQUIRED_ERROR_KEY),
    maxLength(CHAT_TITLE_MAX_LENGTH, CHAT_TITLE_TOO_LONG_ERROR_KEY),
  ),
});

export type ChatTitleEditorFormValue = Infer<typeof chatTitleEditorFormSchema>;
