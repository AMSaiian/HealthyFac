import { type ChatLink, ChatLinkKind } from '@shared/chat/chat';
import { messageSegments } from '@shared/chat/chat-message/chat-message.utils';
import { CHAT_LINK_PLACEHOLDER, CHAT_LINKS_MAX_COUNT, CHAT_TEXT_MAX_LENGTH } from '@shared/chat/chat-limits';

/** The share of the limit from which the character count shows. */
const COUNT_SHOWN_FROM = 0.8;

export interface ComposerState {
  readonly text: string;
  readonly isRunning: boolean;
  readonly isStopping: boolean;
}

/** The translation key of the reason why Send is disabled, or `null` when the message can be sent. */
export function sendDisabledReason(state: ComposerState): string | null {
  if (state.isStopping) {
    return 'CHAT.COMPOSER.REASON_STOPPING';
  }
  if (state.isRunning) {
    return 'CHAT.COMPOSER.REASON_RUNNING';
  }
  const length = state.text.trim().length;
  if (length === 0) {
    return 'CHAT.COMPOSER.REASON_EMPTY';
  }
  return length > CHAT_TEXT_MAX_LENGTH ? 'CHAT.COMPOSER.REASON_TOO_LONG' : null;
}

/** Tells whether the character count shows: near the limit and beyond it. */
export function isCountShown(textLength: number): boolean {
  return textLength >= CHAT_TEXT_MAX_LENGTH * COUNT_SHOWN_FROM;
}

/**
 * Tells whether a click on Stop is deliberate: a keyboard click (`detail` 0) or the first click of a series. The
 * second click of a double-click on Send lands on Stop, because Send turns into Stop while the turn runs.
 */
export function isDeliberateStopClick(detail: number): boolean {
  return detail <= 1;
}

/** What the composer sends: the trimmed text (one placeholder per link) and the links in the order of the text. */
export interface ChatComposerSend {
  readonly text: string;
  readonly links: readonly ChatLink[];
}

/** The value of a mention chip in the editor. The kind is a string, because the DOM can hold any value. */
export interface MentionValue {
  readonly kind: string;
  readonly entityId: string;
  readonly label: string;
}

/** One insert of the editor content: a text or a mention chip. */
export interface ComposerOp {
  readonly insert: string | { readonly mention: MentionValue };
}

/** Tells whether a string from the DOM is one of the chat link kinds. */
export function isChatLinkKind(kind: string): kind is ChatLinkKind {
  return (Object.values(ChatLinkKind) as readonly string[]).includes(kind);
}

function isLinkable(mention: MentionValue, links: readonly ChatLink[]): boolean {
  return (
    isChatLinkKind(mention.kind) &&
    mention.entityId !== '' &&
    links.length < CHAT_LINKS_MAX_COUNT &&
    !links.some((link) => link.kind === mention.kind && link.entityId === mention.entityId)
  );
}

/**
 * Turns the editor content into the message to send. A text adds itself without a typed placeholder. A mention adds
 * one placeholder and one link; a mention of an entity that an earlier chip holds, a mention over the limit, and a
 * mention of an invalid kind add the text `@label` instead.
 */
export function composerSend(ops: readonly ComposerOp[]): ChatComposerSend {
  let text = '';
  const links: ChatLink[] = [];
  for (const { insert } of ops) {
    if (typeof insert === 'string') {
      text += insert.replaceAll(CHAT_LINK_PLACEHOLDER, '');
    } else if (isLinkable(insert.mention, links)) {
      text += CHAT_LINK_PLACEHOLDER;
      links.push({
        kind: insert.mention.kind as ChatLinkKind,
        entityId: insert.mention.entityId,
        label: insert.mention.label,
        position: links.length,
      });
    } else {
      text += `@${insert.mention.label}`;
    }
  }
  return { text: text.trim(), links };
}

/**
 * Builds the editor content back from a sent text and its links: each placeholder becomes the chip of its link. It
 * uses the split of `messageSegments`, so a count mismatch gives the whole text and no chip, as in the message.
 */
export function composerContent(text: string, links: readonly ChatLink[]): ComposerOp[] {
  return messageSegments(text, links).map((segment): ComposerOp =>
    'link' in segment
      ? {
          insert: {
            mention: { kind: segment.link.kind, entityId: segment.link.entityId, label: segment.link.label },
          },
        }
      : { insert: segment.text },
  );
}
