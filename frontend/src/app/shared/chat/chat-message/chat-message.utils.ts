import { MachineActionType } from '@machines/machine-actions';
import { DRAFT_ID_QUERY_PARAM, WORK_ORDER_DRAFTS_PATH } from '@work-orders/work-order-links';
import {
  ChatActivity,
  type ChatDraft,
  ChatDraftKind,
  ChatErrorCode,
  type ChatLink,
  type ChatMessage,
  ChatMessageKind,
  ChatMessageState,
} from '@shared/chat/chat';
import { CHAT_LINK_PLACEHOLDER } from '@shared/chat/chat-limits';
import type { NotificationJump } from '@shared/notifications/notification.store.utils';

const ACTIVITY_KEYS: Readonly<Record<ChatActivity, string>> = {
  [ChatActivity.Machines]: 'CHAT.ACTIVITY.MACHINES',
  [ChatActivity.Signals]: 'CHAT.ACTIVITY.SIGNALS',
  [ChatActivity.Cases]: 'CHAT.ACTIVITY.CASES',
  [ChatActivity.WorkOrders]: 'CHAT.ACTIVITY.WORK_ORDERS',
  [ChatActivity.People]: 'CHAT.ACTIVITY.PEOPLE',
  [ChatActivity.Schedule]: 'CHAT.ACTIVITY.SCHEDULE',
  [ChatActivity.Manuals]: 'CHAT.ACTIVITY.MANUALS',
  [ChatActivity.Files]: 'CHAT.ACTIVITY.FILES',
  [ChatActivity.Drafts]: 'CHAT.ACTIVITY.DRAFTS',
  [ChatActivity.General]: 'CHAT.ACTIVITY.GENERAL',
};

const KIND_KEYS: Readonly<Record<ChatMessageKind, string | null>> = {
  [ChatMessageKind.Answer]: null,
  [ChatMessageKind.Refusal]: 'CHAT.KINDS.REFUSAL',
  [ChatMessageKind.Unanswerable]: 'CHAT.KINDS.UNANSWERABLE',
  [ChatMessageKind.BlockedNotice]: 'CHAT.KINDS.BLOCKED_NOTICE',
};

const FAILURE_KEYS: Readonly<Record<ChatErrorCode, string>> = {
  [ChatErrorCode.TimeLimit]: 'CHAT.NOTES.TIME_LIMIT',
  [ChatErrorCode.ProviderUnavailable]: 'CHAT.NOTES.PROVIDER_UNAVAILABLE',
  [ChatErrorCode.OutputLimit]: 'CHAT.NOTES.OUTPUT_LIMIT',
};

/** One part of a user message: a run of text, or the chip of a link. */
export type MessageSegment = { readonly text: string } | { readonly link: ChatLink };

/**
 * Splits the stored text at each placeholder and puts the link of the same order in its place. A text whose
 * placeholder count differs from the link count (an old message) stays one text segment.
 */
export function messageSegments(text: string, links: readonly ChatLink[]): MessageSegment[] {
  const parts = text.split(CHAT_LINK_PLACEHOLDER);
  if (parts.length - 1 !== links.length) {
    return [{ text }];
  }
  const ordered = [...links].sort((left, right) => left.position - right.position);
  const segments: MessageSegment[] = [];
  parts.forEach((part, index) => {
    if (part !== '') {
      segments.push({ text: part });
    }
    if (index < ordered.length) {
      segments.push({ link: ordered[index] });
    }
  });
  return segments;
}

/** Tells whether the clamped text hides lines: its content is taller than its box. */
export function isClamped(scrollHeight: number, clientHeight: number): boolean {
  return scrollHeight > clientHeight;
}

const ACTIVITY_ICONS: Readonly<Record<ChatActivity | 'reasoning', string>> = {
  reasoning: 'pi pi-sparkles',
  [ChatActivity.Machines]: 'pi pi-cog',
  [ChatActivity.Signals]: 'pi pi-wave-pulse',
  [ChatActivity.Cases]: 'pi pi-wrench',
  [ChatActivity.WorkOrders]: 'pi pi-clipboard',
  [ChatActivity.People]: 'pi pi-users',
  [ChatActivity.Schedule]: 'pi pi-calendar-clock',
  [ChatActivity.Manuals]: 'pi pi-book',
  [ChatActivity.Files]: 'pi pi-folder',
  [ChatActivity.Drafts]: 'pi pi-file-edit',
  [ChatActivity.General]: 'pi pi-clock',
};

/** The translation key of the status line while the model reasons and no tool runs. */
export const REASONING_KEY = 'CHAT.ACTIVITY.REASONING';

/** The icon of the status line: sparkles for no activity, else the icon of the tool group. */
export function activityIcon(activity: ChatActivity | null): string {
  return ACTIVITY_ICONS[activity ?? 'reasoning'];
}

/** The status line of a running turn: its icon and translation key. */
export interface TurnStatus {
  readonly icon: string;
  readonly key: string;
}

/**
 * The status line of a message, or `null` for none. A running turn shows it while the HTML is empty (reasoning or a
 * tool) and while a tool runs under the text. Text without an activity needs no line.
 */
export function turnStatus(isStreaming: boolean, html: string, activity: ChatActivity | null): TurnStatus | null {
  if (!isStreaming || (html !== '' && activity === null)) {
    return null;
  }
  return { icon: activityIcon(activity), key: activityKey(activity) ?? REASONING_KEY };
}

/** The translation key of the activity line, or `null` for no activity. */
export function activityKey(activity: ChatActivity | null): string | null {
  return activity === null ? null : ACTIVITY_KEYS[activity];
}

/**
 * The translation key of the note under a message, or `null` for none. A fixed kind (refusal, unanswerable, blocked)
 * replaces the empty text; a cancelled, failed, or interrupted state adds a note under the text.
 */
export function messageNoteKey(message: Pick<ChatMessage, 'kind' | 'state' | 'errorCode'>): string | null {
  if (message.state === ChatMessageState.Cancelled) {
    return 'CHAT.NOTES.CANCELLED';
  }
  if (message.state === ChatMessageState.Interrupted) {
    return 'CHAT.NOTES.INTERRUPTED';
  }
  if (message.state === ChatMessageState.Failed) {
    return message.errorCode === null ? 'CHAT.NOTES.FAILED' : FAILURE_KEYS[message.errorCode];
  }
  return message.kind === null ? null : KIND_KEYS[message.kind];
}

/** How each kind of draft opens its review: the work order drafts page, or the machine drafts action of the chat. */
const DRAFT_JUMPS: Readonly<Record<ChatDraftKind, (draft: ChatDraft, chatId: string) => NotificationJump>> = {
  [ChatDraftKind.WorkOrder]: (draft) => ({
    type: 'route',
    commands: [WORK_ORDER_DRAFTS_PATH],
    queryParams: { [DRAFT_ID_QUERY_PARAM]: draft.draftId },
  }),
  [ChatDraftKind.Machine]: (_draft, chatId) => machineDraftsOfChat(chatId),
  [ChatDraftKind.Metric]: (_draft, chatId) => machineDraftsOfChat(chatId),
  [ChatDraftKind.Status]: (_draft, chatId) => machineDraftsOfChat(chatId),
  [ChatDraftKind.OperatingPhase]: (_draft, chatId) => machineDraftsOfChat(chatId),
};

const DRAFT_KIND_ICONS: Readonly<Record<ChatDraftKind, string>> = {
  [ChatDraftKind.Machine]: 'pi pi-cog',
  [ChatDraftKind.Metric]: 'pi pi-chart-line',
  [ChatDraftKind.Status]: 'pi pi-flag',
  [ChatDraftKind.OperatingPhase]: 'pi pi-sliders-h',
  [ChatDraftKind.WorkOrder]: 'pi pi-clipboard',
};

/** The icon of a draft chip. */
export function draftKindIcon(kind: ChatDraftKind): string {
  return DRAFT_KIND_ICONS[kind];
}

/** Tells whether the footer (time and delete button) shows: a streaming reply has none until it ends. */
export function isFooterShown(message: Pick<ChatMessage, 'state'>): boolean {
  return message.state !== ChatMessageState.Streaming;
}

function machineDraftsOfChat(chatId: string): NotificationJump {
  return { type: 'action', action: { type: MachineActionType.Drafts, payload: { chatId } } };
}

/** The kinds that have a jump. A test compares them with the kinds of the backend. */
export const CHAT_DRAFT_JUMP_KINDS: readonly ChatDraftKind[] = Object.keys(DRAFT_JUMPS) as ChatDraftKind[];

/** Where the jump of a draft chip goes, or `null` while the draft is not created (the turn did not complete). */
export function chatDraftJumpOf(draft: ChatDraft, chatId: string): NotificationJump | null {
  return draft.isCommitted ? DRAFT_JUMPS[draft.kind](draft, chatId) : null;
}
