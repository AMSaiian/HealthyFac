/** The limits of a chat message. They mirror `ChatLimits` of the Insights service. */
export const CHAT_TEXT_MAX_LENGTH = 2000;
export const CHAT_LINKS_MAX_COUNT = 10;

/** The longest chat title. It mirrors `Chat.TitleMaxLength` of the Insights service. */
export const CHAT_TITLE_MAX_LENGTH = 80;

/** The character that stands for one link in the stored text (U+FFFC). It mirrors `ChatMessageText.Placeholder`. */
export const CHAT_LINK_PLACEHOLDER = '\uFFFC';
