import { CHAT_LINK_PLACEHOLDER } from '@shared/chat/chat-limits';
import {
  ChatActivity,
  type ChatDraft,
  ChatDraftKind,
  ChatErrorCode,
  type ChatLink,
  ChatLinkKind,
  ChatMessageKind,
  ChatMessageState,
} from '@shared/chat/chat';
import {
  activityIcon,
  activityKey,
  chatDraftJumpOf,
  draftKindIcon,
  isClamped,
  isFooterShown,
  messageNoteKey,
  messageSegments,
  turnStatus,
} from '@shared/chat/chat-message/chat-message.utils';

function link(label: string, position: number): ChatLink {
  return { kind: ChatLinkKind.Machine, entityId: label, label, position };
}

describe('chat-message.utils', { tags: ['Chat'] }, () => {
  it('isClamped_WithMoreContentThanBox_ReturnsTrue', () => {
    expect(isClamped(73, 72)).toBe(true);
  });

  it('isClamped_WithContentEqualToBox_ReturnsFalse', () => {
    expect(isClamped(72, 72)).toBe(false);
  });

  it('activityKey_WithNoActivity_ReturnsNull', () => {
    expect(activityKey(null)).toBeNull();
  });

  it('activityKey_WithGeneral_ReturnsItsKey', () => {
    expect(activityKey(ChatActivity.General)).toBe('CHAT.ACTIVITY.GENERAL');
  });

  it('activityKey_WithWorkOrders_ReturnsItsKey', () => {
    expect(activityKey(ChatActivity.WorkOrders)).toBe('CHAT.ACTIVITY.WORK_ORDERS');
  });

  it('messageNoteKey_WithAFailedStateAndAnOutputLimit_ReturnsTheCutKey', () => {
    const key = messageNoteKey({
      kind: null,
      state: ChatMessageState.Failed,
      errorCode: ChatErrorCode.OutputLimit,
    });

    expect(key).toBe('CHAT.NOTES.OUTPUT_LIMIT');
  });

  it('messageNoteKey_WithACancelledState_ReturnsTheCancelledKey', () => {
    const key = messageNoteKey({ kind: null, state: ChatMessageState.Cancelled, errorCode: null });

    expect(key).toBe('CHAT.NOTES.CANCELLED');
  });

  it('messageNoteKey_WithACompletedRefusal_ReturnsTheRefusalKey', () => {
    const key = messageNoteKey({
      kind: ChatMessageKind.Refusal,
      state: ChatMessageState.Completed,
      errorCode: null,
    });

    expect(key).toBe('CHAT.KINDS.REFUSAL');
  });

  it('messageNoteKey_WithACompletedAnswer_ReturnsNull', () => {
    const key = messageNoteKey({
      kind: ChatMessageKind.Answer,
      state: ChatMessageState.Completed,
      errorCode: null,
    });

    expect(key).toBeNull();
  });

  it('chatDraftJumpOf_WithACommittedWorkOrderDraft_OpensTheWorkOrderDraftsWithTheDraft', () => {
    const draft: ChatDraft = {
      kind: ChatDraftKind.WorkOrder,
      draftId: 'd1',
      title: 'Seal',
      targetMachineId: null,
      isCommitted: true,
    };

    expect(chatDraftJumpOf(draft, 'c1')).toEqual({
      type: 'route',
      commands: ['/work-orders/drafts'],
      queryParams: { draftId: 'd1' },
    });
  });

  it('chatDraftJumpOf_WithACommittedMetricDraft_OpensTheMachineDraftsOfTheChat', () => {
    const draft: ChatDraft = {
      kind: ChatDraftKind.Metric,
      draftId: 'd2',
      title: 'Bearing',
      targetMachineId: 'm1',
      isCommitted: true,
    };

    expect(chatDraftJumpOf(draft, 'c1')).toEqual({
      type: 'action',
      action: { type: 'machines.drafts', payload: { chatId: 'c1' } },
    });
  });

  it('chatDraftJumpOf_WithAnUncommittedDraft_ReturnsNull', () => {
    const draft: ChatDraft = {
      kind: ChatDraftKind.Machine,
      draftId: 'd3',
      title: 'Pump',
      targetMachineId: null,
      isCommitted: false,
    };

    expect(chatDraftJumpOf(draft, 'c1')).toBeNull();
  });

  it('activityIcon_ForEveryActivityAndNull_ReturnsAnIcon', () => {
    const icons = [null, ...Object.values(ChatActivity)].map((activity) => activityIcon(activity));

    expect(icons.every((icon) => icon.startsWith('pi pi-'))).toBe(true);
  });

  it('turnStatus_WhenNotStreaming_ReturnsNull', () => {
    expect(turnStatus(false, '', null)).toBeNull();
  });

  it('turnStatus_WhenStreamingWithEmptyHtmlAndNoActivity_ReturnsReasoning', () => {
    expect(turnStatus(true, '', null)).toEqual({ icon: 'pi pi-sparkles', key: 'CHAT.ACTIVITY.REASONING' });
  });

  it('turnStatus_WhenStreamingWithHtmlAndNoActivity_ReturnsNull', () => {
    expect(turnStatus(true, '<p>a</p>', null)).toBeNull();
  });

  it('turnStatus_WhenStreamingWithHtmlAndTheScheduleActivity_ReturnsTheCalendarStatus', () => {
    expect(turnStatus(true, '<p>a</p>', ChatActivity.Schedule)).toEqual({
      icon: 'pi pi-calendar-clock',
      key: 'CHAT.ACTIVITY.SCHEDULE',
    });
  });

  it('isFooterShown_ForAStreamingMessage_ReturnsFalse', () => {
    expect(isFooterShown({ state: ChatMessageState.Streaming })).toBe(false);
  });

  it('isFooterShown_ForCompletedCancelledAndFailedMessages_ReturnsTrue', () => {
    const states = [ChatMessageState.Completed, ChatMessageState.Cancelled, ChatMessageState.Failed];

    expect(states.every((state) => isFooterShown({ state }))).toBe(true);
  });

  it('draftKindIcon_ForEveryDraftKind_ReturnsAnIcon', () => {
    const icons = Object.values(ChatDraftKind).map((kind) => draftKindIcon(kind));

    expect(icons.every((icon) => icon.startsWith('pi pi-'))).toBe(true);
  });

  it('messageSegments_WithTwoPlaceholdersAndTwoLinks_GivesFourSegmentsInOrder', () => {
    const links = [link('A', 0), link('B', 1)];

    const segments = messageSegments(`Fix ${CHAT_LINK_PLACEHOLDER} for ${CHAT_LINK_PLACEHOLDER}`, links);

    expect(segments).toEqual([{ text: 'Fix ' }, { link: links[0] }, { text: ' for ' }, { link: links[1] }]);
  });

  it('messageSegments_WithATextWithoutPlaceholdersAndTwoLinks_GivesOneTextSegment', () => {
    expect(messageSegments('Plain', [link('A', 0), link('B', 1)])).toEqual([{ text: 'Plain' }]);
  });

  it('messageSegments_WithTheLinksInReverseOrder_PlacesThemByPosition', () => {
    const links = [link('B', 1), link('A', 0)];

    const segments = messageSegments(`${CHAT_LINK_PLACEHOLDER}${CHAT_LINK_PLACEHOLDER}`, links);

    expect(segments).toEqual([{ link: links[1] }, { link: links[0] }]);
  });
});
