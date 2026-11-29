import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { TestBed } from '@angular/core/testing';
import { provideTranslateService } from '@ngx-translate/core';
import { ConfirmationService, MessageService } from 'primeng/api';

import {
  ChatLinkKind,
  type ChatMessage,
  ChatMessageRole,
  ChatMessageState,
  ChatState as ChatStateValue,
  type ChatTurn,
  type ChatTurnUpdate,
} from '@shared/chat/chat';
import { ChatStore } from '@shared/chat/chat.store';
import { STOP_RELOAD_DELAY_MILLISECONDS } from '@shared/chat/chat.store.utils';
import { CHAT_LINK_PLACEHOLDER } from '@shared/chat/chat-limits';
import { LOOKUP_DEBOUNCE_MILLISECONDS } from '@shared/lookups/lookup-options';
import { provideFakeAuthStore } from '@shared/security/testing/fake-auth-store';
import {
  createFakeRealtimeConnection,
  provideFakeRealtimeConnection,
} from '@shared/realtime/testing/fake-realtime-connection';

const CHATS = '/api/insights/v1/chats';

function message(sequence: number): ChatMessage {
  return {
    id: `m${sequence}`,
    sequence,
    role: ChatMessageRole.User,
    kind: null,
    state: ChatMessageState.Completed,
    text: `t${sequence}`,
    html: null,
    createdAt: '2026-01-01T00:00:00Z',
    errorCode: null,
    links: [],
    drafts: [],
  };
}

function update(sequence: number, html: string): ChatTurnUpdate {
  return { chatId: 'c1', messageId: 'a1', sequence, html, activity: null };
}

describe('ChatStore', { tags: ['Chat'] }, () => {
  const toast = vi.fn();
  const confirm = vi.fn();
  const ensureValidFor = vi.fn().mockResolvedValue(undefined);

  beforeEach(() => {
    toast.mockClear();
    confirm.mockClear();
    ensureValidFor.mockClear();
  });

  function setup(): {
    store: InstanceType<typeof ChatStore>;
    http: HttpTestingController;
    connection: ReturnType<typeof createFakeRealtimeConnection>;
  } {
    const connection = createFakeRealtimeConnection();
    TestBed.configureTestingModule({
      providers: [
        provideHttpClient(),
        provideHttpClientTesting(),
        provideTranslateService(),
        { provide: MessageService, useValue: { add: toast } },
        { provide: ConfirmationService, useValue: { confirm } },
        provideFakeRealtimeConnection(connection),
        provideFakeAuthStore({ ensureValidFor }),
      ],
    });
    return { store: TestBed.inject(ChatStore), http: TestBed.inject(HttpTestingController), connection };
  }

  it('applyUpdate_WithAStaleSequence_ChangesNothing', () => {
    const { store } = setup();
    store.applyUpdate(update(3, 'new'));

    store.applyUpdate(update(2, 'old'));

    expect(store.running()['c1'].html).toBe('new');
  });

  it('applyUpdate_FromTheRealtimeConnection_StoresTheRunningTurn', () => {
    const { store, connection } = setup();

    connection.chatUpdates$.next(update(1, 'Hi'));

    expect(store.running()['c1'].html).toBe('Hi');
  });

  it('applyEnd_ForAChat_ClearsItsRunningTurn', () => {
    const { store } = setup();
    store.applyUpdate(update(1, 'Hi'));

    store.applyEnd({ chatId: 'c1', messageId: 'a1', state: ChatMessageState.Completed });

    expect(store.running()['c1']).toBeUndefined();
  });

  it('loadOlder_AfterTheOldestPage_SendsNoRequest', () => {
    const { store, http } = setup();
    store.openChat('c1');
    http.expectOne(`${CHATS}/c1`).flush({ id: 'c1', title: 'T', state: ChatStateValue.Open, messageCount: 1 });
    http
      .expectOne((request) => request.url === `${CHATS}/c1/messages`)
      .flush({ items: [message(1)], nextBefore: null });

    store.loadOlder();

    http.expectNone((request) => request.url === `${CHATS}/c1/messages`);
    expect(store.messages().length).toBe(1);
  });

  it('loadOlder_WithANextBefore_AppendsTheOlderPage', () => {
    const { store, http } = setup();
    store.openChat('c1');
    http.expectOne(`${CHATS}/c1`).flush({ id: 'c1', title: 'T', state: ChatStateValue.Open, messageCount: 2 });
    http.expectOne((request) => request.url === `${CHATS}/c1/messages`).flush({ items: [message(2)], nextBefore: 2 });

    store.loadOlder();
    const request = http.expectOne((candidate) => candidate.url === `${CHATS}/c1/messages`);
    request.flush({ items: [message(1)], nextBefore: null });

    expect(request.request.params.get('before')).toBe('2');
    expect(store.messages().map((item) => item.sequence)).toEqual([2, 1]);
  });

  it('openChat_WithAnUnknownId_SetsTheNotFoundState', () => {
    const { store, http } = setup();

    store.openChat('missing');
    http.expectOne(`${CHATS}/missing`).flush(null, { status: 404, statusText: 'Not Found' });
    http.match((request) => request.url === `${CHATS}/missing/messages`);

    expect(store.isNotFound()).toBe(true);
  });

  it('openChat_WhenTheMessagesAnswerNotFoundFirst_ShowsNoToastAndTheNotFoundState', () => {
    const { store, http } = setup();

    store.openChat('missing');
    http
      .expectOne((request) => request.url === `${CHATS}/missing/messages`)
      .flush(null, { status: 404, statusText: 'Not Found' });

    expect(store.isNotFound()).toBe(true);
    expect(toast).not.toHaveBeenCalled();
  });

  it('openChat_WhenTheLoadFailsWithAServerError_ShowsAnErrorToastAndNoNotFoundState', () => {
    const { store, http } = setup();

    store.openChat('c1');
    http.expectOne(`${CHATS}/c1`).flush(null, { status: 500, statusText: 'Server Error' });

    expect(toast).toHaveBeenCalledTimes(1);
    expect(store.isNotFound()).toBe(false);
  });

  it('openChat_WhenTheChatChangesBeforeTheFirstAnswer_KeepsTheLoadingFlag', () => {
    const { store, http } = setup();
    store.openChat('a');
    store.openChat('b');

    expect(store.isLoading()).toBe(true);
    http.expectOne(`${CHATS}/b`);
  });

  it('loadOlder_AfterAChatSwitchDuringAnOlderLoad_SendsTheRequestOfTheNewChat', () => {
    const { store, http } = setup();
    store.openChat('a');
    http.expectOne(`${CHATS}/a`).flush({ id: 'a', title: 'A', state: ChatStateValue.Open, messageCount: 2 });
    http.expectOne((request) => request.url === `${CHATS}/a/messages`).flush({ items: [message(2)], nextBefore: 2 });
    store.loadOlder();
    store.openChat('b');
    http.expectOne(`${CHATS}/b`).flush({ id: 'b', title: 'B', state: ChatStateValue.Open, messageCount: 2 });
    http.expectOne((request) => request.url === `${CHATS}/b/messages`).flush({ items: [message(2)], nextBefore: 2 });

    store.loadOlder();

    http.expectOne((request) => request.url === `${CHATS}/b/messages` && request.params.get('before') === '2');
  });

  it('applyEnd_ForTheOpenChat_KeepsTheOlderPageAndPutsTheNewReplyFirst', () => {
    const { store, http } = setup();
    store.openChat('c1');
    http.expectOne(`${CHATS}/c1`).flush({ id: 'c1', title: 'T', state: ChatStateValue.Open, messageCount: 2 });
    http.expectOne((request) => request.url === `${CHATS}/c1/messages`).flush({ items: [message(2)], nextBefore: 2 });
    store.loadOlder();
    http
      .expectOne((request) => request.url === `${CHATS}/c1/messages`)
      .flush({ items: [message(1)], nextBefore: null });

    store.applyEnd({ chatId: 'c1', messageId: 'm3', state: ChatMessageState.Completed });
    http.expectOne(`${CHATS}/c1`).flush({ id: 'c1', title: 'T', state: ChatStateValue.Open, messageCount: 3 });
    http
      .expectOne((request) => request.url === `${CHATS}/c1/messages`)
      .flush({ items: [message(3), message(2)], nextBefore: 2 });

    expect(store.messages().map((item) => item.sequence)).toEqual([3, 2, 1]);
    expect(store.chat()?.messageCount).toBe(3);
  });

  function turn(chatId: string, userSequence: number): ChatTurn {
    return {
      chat: { id: chatId, title: 'T', state: ChatStateValue.Open, messageCount: userSequence + 1 },
      user: { ...message(userSequence), id: `u${userSequence}`, text: 'Question' },
      assistant: {
        ...message(userSequence + 1),
        id: `a${userSequence + 1}`,
        role: ChatMessageRole.Assistant,
        text: 'Answer',
      },
    };
  }

  async function openEmptyChat(store: InstanceType<typeof ChatStore>, http: HttpTestingController): Promise<void> {
    store.openChat('c1');
    http.expectOne(`${CHATS}/c1`).flush({ id: 'c1', title: 'T', state: ChatStateValue.Open, messageCount: 0 });
    http.expectOne((request) => request.url === `${CHATS}/c1/messages`).flush({ items: [], nextBefore: null });
    await Promise.resolve();
  }

  it('send_WithAnOpenChat_AsksForAFreshTokenThenPostsTheMessage', async () => {
    const { store, http } = setup();
    await openEmptyChat(store, http);

    store.send({ text: 'Hello', links: [] });
    await vi.waitFor(() => {
      http.expectOne(`${CHATS}/c1/messages`);
    });

    expect(ensureValidFor).toHaveBeenCalledWith(90);
    expect(store.isSending()).toBe(true);
    expect(store.viewMessages().map((item) => item.text)).toEqual(['', 'Hello']);
  });

  it('send_WhenTheAnswerArrives_ReplacesThePendingMessagesWithTheTurn', async () => {
    const { store, http } = setup();
    await openEmptyChat(store, http);
    store.send({ text: 'Hello', links: [] });
    await vi.waitFor(() => {
      http.expectOne(`${CHATS}/c1/messages`).flush(turn('c1', 1));
    });

    expect(store.isSending()).toBe(false);
    expect(store.sends()).toEqual({});
    expect(store.messages().map((item) => item.text)).toEqual(['Answer', 'Question']);
  });

  it('send_WithoutAnOpenChat_CreatesTheChatAndNamesItForThePage', async () => {
    const { store, http } = setup();

    store.send({ text: 'Hello', links: [] });
    await vi.waitFor(() => {
      http.expectOne(CHATS).flush(turn('new1', 1));
    });

    expect(store.createdChatId()).toBe('new1');
    expect(store.openChatId()).toBe('new1');
  });

  it('send_WhenTheServerAnswersTurnInProgress_ShowsTheStoppingToastAndKeepsNoPendingMessage', async () => {
    const { store, http } = setup();
    await openEmptyChat(store, http);
    store.send({ text: 'Hello', links: [] });
    await vi.waitFor(() => {
      http.expectOne(`${CHATS}/c1/messages`).flush(null, { status: 409, statusText: 'Conflict' });
    });

    expect(toast).toHaveBeenCalledWith(expect.objectContaining({ detail: 'CHAT.ERRORS.TURN_IN_PROGRESS' }));
    expect(store.sends()).toEqual({});
    expect(store.isSending()).toBe(false);
  });

  it('stop_WhileSending_SetsStoppingUntilTheEndPush', async () => {
    const { store, http } = setup();
    await openEmptyChat(store, http);
    store.send({ text: 'Hello', links: [] });
    await vi.waitFor(() => {
      http.expectOne(`${CHATS}/c1/messages`);
    });

    store.stop();
    const stoppingAfterStop = store.isStopping();
    store.applyEnd({ chatId: 'c1', messageId: 'a2', state: ChatMessageState.Cancelled });
    http.expectOne(`${CHATS}/c1`).flush({ id: 'c1', title: 'T', state: ChatStateValue.Open, messageCount: 2 });
    http
      .expectOne((request) => request.url === `${CHATS}/c1/messages`)
      .flush({ items: [message(2)], nextBefore: null });

    expect(stoppingAfterStop).toBe(true);
    expect(store.isStopping()).toBe(false);
    expect(store.isSending()).toBe(false);
  });

  it('stop_WhenNoEndPushComes_ReloadsAfterFiveSecondsAndEndsStopping', async () => {
    const { store, http } = setup();
    await openEmptyChat(store, http);
    store.send({ text: 'Hello', links: [] });
    await vi.waitFor(() => {
      http.expectOne(`${CHATS}/c1/messages`);
    });
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
    try {
      store.stop();

      vi.advanceTimersByTime(STOP_RELOAD_DELAY_MILLISECONDS);
      http.expectOne(`${CHATS}/c1`).flush({ id: 'c1', title: 'T', state: ChatStateValue.Open, messageCount: 2 });
      http
        .expectOne((request) => request.url === `${CHATS}/c1/messages`)
        .flush({ items: [message(2)], nextBefore: null });

      expect(store.isStopping()).toBe(false);
    } finally {
      vi.useRealTimers();
    }
  });

  it('requestDeleteMessage_AfterTheConfirmation_RemovesTheMessageAndItsReply', () => {
    const { store, http } = setup();
    store.openChat('c1');
    http.expectOne(`${CHATS}/c1`).flush({ id: 'c1', title: 'T', state: ChatStateValue.Open, messageCount: 3 });
    http
      .expectOne((request) => request.url === `${CHATS}/c1/messages`)
      .flush({ items: [message(3), message(2), message(1)], nextBefore: null });

    store.requestDeleteMessage(message(1));
    (confirm.mock.calls[0][0] as { accept: () => void }).accept();
    http.expectOne(`${CHATS}/c1/messages/m1`).flush(null);

    expect(store.messages().map((item) => item.sequence)).toEqual([3]);
  });

  it('requestDeleteChat_AfterTheConfirmation_DeletesTheChatAndClosesIt', () => {
    const { store, http } = setup();
    store.openChat('c1');
    http.expectOne(`${CHATS}/c1`).flush({ id: 'c1', title: 'T', state: ChatStateValue.Open, messageCount: 0 });
    http.expectOne((request) => request.url === `${CHATS}/c1/messages`).flush({ items: [], nextBefore: null });

    store.requestDeleteChat('c1');
    (confirm.mock.calls[0][0] as { accept: () => void }).accept();
    http.expectOne(`${CHATS}/c1`).flush(null);

    expect(store.deletedChat()).toEqual({ chatId: 'c1', wasOpen: true });
    expect(store.openChatId()).toBeNull();
  });

  it('requestDeleteChat_ForAnotherChat_KeepsTheOpenChat', () => {
    const { store, http } = setup();
    store.openChat('c1');
    http.expectOne(`${CHATS}/c1`).flush({ id: 'c1', title: 'T', state: ChatStateValue.Open, messageCount: 0 });
    http.expectOne((request) => request.url === `${CHATS}/c1/messages`).flush({ items: [], nextBefore: null });

    store.requestDeleteChat('c2');
    (confirm.mock.calls[0][0] as { accept: () => void }).accept();
    http.expectOne(`${CHATS}/c2`).flush(null);

    expect(store.deletedChat()).toEqual({ chatId: 'c2', wasOpen: false });
    expect(store.openChatId()).toBe('c1');
  });

  it('renameChat_OfTheOpenChat_PatchesTheHeaderAndRaisesRenamedChat', () => {
    const { store, http } = setup();
    store.openChat('c1');
    http.expectOne(`${CHATS}/c1`).flush({ id: 'c1', title: 'Old', state: ChatStateValue.Open, messageCount: 0 });
    http.expectOne((request) => request.url === `${CHATS}/c1/messages`).flush({ items: [], nextBefore: null });

    store.renameChat('c1', 'New');
    const request = http.expectOne(`${CHATS}/c1/title`);
    request.flush({ id: 'c1', title: 'New', state: ChatStateValue.Open, messageCount: 0 });

    expect(request.request.method).toBe('PUT');
    expect(request.request.body).toEqual({ title: 'New' });
    expect(store.chat()?.title).toBe('New');
    expect(store.renamedChat()).toEqual({ chatId: 'c1', title: 'New' });
    expect(toast).toHaveBeenCalledWith(expect.objectContaining({ detail: 'CHAT.TOASTS.CHAT_RENAMED' }));
  });

  it('renameChat_WhileAnAnswerRuns_ToastsTheKeyAndChangesNothing', () => {
    const { store, http } = setup();

    store.renameChat('c1', 'New');
    http.expectOne(`${CHATS}/c1/title`).flush(null, { status: 409, statusText: 'Conflict' });

    expect(store.renamedChat()).toBeNull();
    expect(toast).toHaveBeenCalledWith(expect.objectContaining({ detail: 'CHAT.ERRORS.RENAME_TURN_IN_PROGRESS' }));
  });

  it('renameChat_OfAChatThatDoesNotExist_RaisesListStale', () => {
    const { store, http } = setup();

    store.renameChat('c1', 'New');
    http.expectOne(`${CHATS}/c1/title`).flush(null, { status: 404, statusText: 'Not Found' });

    expect(store.listStale()).toBe(1);
    expect(store.renamedChat()).toBeNull();
  });
  it('send_WhenAnotherChatIsOpenedDuringTheSend_KeepsTheOtherChatUnchangedWhenTheAnswerArrives', async () => {
    const { store, http } = setup();
    await openEmptyChat(store, http);
    store.send({ text: 'Hello', links: [] });
    const sendRequest = await vi.waitFor(() => http.expectOne(`${CHATS}/c1/messages`));

    store.openChat('c2');
    http.expectOne(`${CHATS}/c2`).flush({ id: 'c2', title: 'Other', state: ChatStateValue.Open, messageCount: 0 });
    http.expectOne((request) => request.url === `${CHATS}/c2/messages`).flush({ items: [], nextBefore: null });
    const sendingInOther = store.isSending();
    const viewInOther = store.viewMessages();
    sendRequest.flush(turn('c1', 1));

    expect(sendingInOther).toBe(false);
    expect(viewInOther).toEqual([]);
    expect(store.openChatId()).toBe('c2');
    expect(store.messages()).toEqual([]);
    expect(store.chat()?.id).toBe('c2');
  });

  it('send_InASecondChatWhileTheFirstSends_PostsToTheSecondChat', async () => {
    const { store, http } = setup();
    await openEmptyChat(store, http);
    store.send({ text: 'Hello', links: [] });
    await vi.waitFor(() => {
      http.expectOne(`${CHATS}/c1/messages`);
    });
    store.openChat('c2');
    http.expectOne(`${CHATS}/c2`).flush({ id: 'c2', title: 'Other', state: ChatStateValue.Open, messageCount: 0 });
    http.expectOne((request) => request.url === `${CHATS}/c2/messages`).flush({ items: [], nextBefore: null });

    store.send({ text: 'Hi', links: [] });
    await vi.waitFor(() => {
      http.expectOne(`${CHATS}/c2/messages`);
    });

    expect(store.isSending()).toBe(true);
  });

  it('applyEnd_ForAnotherChatWhileStopping_KeepsTheStoppingState', async () => {
    const { store, http } = setup();
    await openEmptyChat(store, http);
    store.send({ text: 'Hello', links: [] });
    await vi.waitFor(() => {
      http.expectOne(`${CHATS}/c1/messages`);
    });
    store.stop();

    store.applyEnd({ chatId: 'other', messageId: 'a9', state: ChatMessageState.Completed });

    expect(store.isStopping()).toBe(true);
  });

  it('stop_WithoutASendOfThisTab_ChangesNoState', () => {
    const { store, http } = setup();
    store.openChat('c1');
    http.expectOne(`${CHATS}/c1`).flush({ id: 'c1', title: 'T', state: ChatStateValue.Open, messageCount: 0 });
    http.expectOne((request) => request.url === `${CHATS}/c1/messages`).flush({ items: [], nextBefore: null });

    store.stop();

    expect([store.isStopping(), store.isSending(), store.sends()]).toEqual([false, false, {}]);
  });

  it('send_WhenTheServerAnswersTurnInProgress_GivesTheTextAndTheLinksBack', async () => {
    const { store, http } = setup();
    await openEmptyChat(store, http);
    const message = {
      text: `Keep ${CHAT_LINK_PLACEHOLDER}`,
      links: [{ kind: ChatLinkKind.Machine, entityId: 'm1', label: 'MTC-420', position: 0 }],
    };
    store.send(message);
    await vi.waitFor(() => {
      http.expectOne(`${CHATS}/c1/messages`).flush(null, { status: 409, statusText: 'Conflict' });
    });

    expect(store.unsent()).toEqual(message);
  });

  it('searchMentions_ForTheMachineKind_SendsOnlyTheMachineLookupAndKeepsItsOptions', () => {
    const { store, http } = setup();
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout', 'setInterval', 'clearInterval', 'Date'] });
    try {
      store.searchMentions(ChatLinkKind.Machine, 'mt');

      vi.advanceTimersByTime(LOOKUP_DEBOUNCE_MILLISECONDS);
      http
        .expectOne('/api/core/v1/machines/lookup')
        .flush({ items: [{ id: 'm1', displayName: 'MTC-420', isDeleted: false }] });

      expect(store.mentionOptions()).toEqual([{ kind: ChatLinkKind.Machine, entityId: 'm1', label: 'MTC-420' }]);
      http.verify();
    } finally {
      vi.useRealTimers();
    }
  });

  it('searchMentions_ForAnotherKind_HoldsNoOptionOfTheFirstKindBeforeTheDebounceEnds', () => {
    const { store, http } = setup();
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout', 'setInterval', 'clearInterval', 'Date'] });
    try {
      store.searchMentions(ChatLinkKind.Machine, 'mt');
      vi.advanceTimersByTime(LOOKUP_DEBOUNCE_MILLISECONDS);
      http
        .expectOne('/api/core/v1/machines/lookup')
        .flush({ items: [{ id: 'm1', displayName: 'MTC-420', isDeleted: false }] });

      store.searchMentions(ChatLinkKind.Employee, 'ta');

      expect([store.mentionOptions(), store.isMentionLoading()]).toEqual([[], true]);
    } finally {
      vi.useRealTimers();
    }
  });

  it('openChat_AfterAFailedSend_ClearsTheUnsentMessage', async () => {
    const { store, http } = setup();
    await openEmptyChat(store, http);
    store.send({ text: 'Keep', links: [] });
    await vi.waitFor(() => {
      http.expectOne(`${CHATS}/c1/messages`).flush(null, { status: 409, statusText: 'Conflict' });
    });

    store.openChat(null);

    expect(store.unsent()).toBeNull();
  });

  it('send_ForANewChatWhileAnotherChatStreams_ShowsNoTextOfTheOtherChat', () => {
    const { store } = setup();
    store.applyUpdate({ chatId: 'chat-a', messageId: 'a1', sequence: 1, html: 'Text of chat A', activity: null });

    store.send({ text: 'Hello', links: [] });
    const beforeOwnPush = store.runningTurn();
    store.applyUpdate({ chatId: 'new-chat', messageId: 'n1', sequence: 1, html: 'Own text', activity: null });

    expect(beforeOwnPush).toBeNull();
    expect(store.runningTurn()?.html).toBe('Own text');
  });

  it('applyEnd_ForAnotherChatWhileANewChatSendStops_KeepsStoppingAndCreatesNoNavigation', () => {
    const { store } = setup();
    store.applyUpdate({ chatId: 'chat-a', messageId: 'a1', sequence: 1, html: 'Text of chat A', activity: null });
    store.send({ text: 'Hello', links: [] });
    store.stop();

    store.applyEnd({ chatId: 'chat-a', messageId: 'a1', state: ChatMessageState.Completed });

    expect(store.isStopping()).toBe(true);
    expect(store.createdChatId()).toBeNull();
  });

  it('applyEnd_AfterAStopOfTheFirstTurnOfANewChat_OpensTheNewChat', async () => {
    const { store, http } = setup();
    store.send({ text: 'Hello', links: [] });
    await vi.waitFor(() => {
      expect(http.match(CHATS).length).toBe(1);
    });
    store.stop();

    store.applyEnd({ chatId: 'new1', messageId: 'a1', state: ChatMessageState.Cancelled });

    expect(store.openChatId()).toBe('new1');
    http.expectOne(`${CHATS}/new1`);
    http.expectOne((request) => request.url === `${CHATS}/new1/messages` && request.method === 'GET');
  });

  it('viewMessages_AfterReopeningAChatWhileItsSendRuns_HoldsEachMessageOnce', async () => {
    const { store, http } = setup();
    await openEmptyChat(store, http);
    store.send({ text: 'Hello', links: [] });
    await vi.waitFor(() => {
      http.expectOne(`${CHATS}/c1/messages`);
    });
    store.openChat('c2');
    http.expectOne(`${CHATS}/c2`).flush({ id: 'c2', title: 'Other', state: ChatStateValue.Open, messageCount: 0 });
    http.expectOne((request) => request.url === `${CHATS}/c2/messages`).flush({ items: [], nextBefore: null });

    store.openChat('c1');
    http.expectOne(`${CHATS}/c1`).flush({ id: 'c1', title: 'T', state: ChatStateValue.Open, messageCount: 2 });
    http
      .expectOne((request) => request.url === `${CHATS}/c1/messages` && request.method === 'GET')
      .flush({
        items: [
          { ...message(2), id: 'a2', role: ChatMessageRole.Assistant, state: ChatMessageState.Streaming },
          { ...message(1), id: 'u1' },
        ],
        nextBefore: null,
      });
    store.applyUpdate({ chatId: 'c1', messageId: 'a2', sequence: 1, html: 'Part', activity: null });

    expect(store.viewMessages().map((item) => item.id)).toEqual(['a2', 'u1']);
  });
});
