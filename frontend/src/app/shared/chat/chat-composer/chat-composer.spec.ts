import { TestBed } from '@angular/core/testing';
import { provideTranslateService } from '@ngx-translate/core';

import { ChatLinkKind } from '@shared/chat/chat';
import { ChatComposer } from '@shared/chat/chat-composer/chat-composer';
import { type ChatComposerSend, type ComposerOp, composerSend } from '@shared/chat/chat-composer/chat-composer.utils';
import { CHAT_LINK_PLACEHOLDER, CHAT_LINKS_MAX_COUNT } from '@shared/chat/chat-limits';

interface ComposerInternals {
  onInit(event: { editor: unknown }): void;
  onSend(): void;
  onStop(event: MouseEvent): void;
  onPick(option: { kind: ChatLinkKind; entityId: string; label: string }): void;
}

function setup(ops: readonly ComposerOp[]): {
  emitted: ChatComposerSend[];
  setText: ReturnType<typeof vi.fn>;
} {
  TestBed.configureTestingModule({ providers: [provideTranslateService()] });
  const fixture = TestBed.createComponent(ChatComposer);
  const emitted: ChatComposerSend[] = [];
  fixture.componentInstance.sendRequested.subscribe((message) => emitted.push(message));
  const setText = vi.fn();
  const handlers = new Map<string, (...args: unknown[]) => void>();
  const quill = {
    root: document.createElement('div'),
    keyboard: { addBinding: vi.fn(), bindings: { Enter: [() => true, () => false] } },
    on: (name: string, handler: (...args: unknown[]) => void) => handlers.set(name, handler),
    getContents: () => ({ ops }),
    setText,
  };
  const composer = fixture.componentInstance as unknown as ComposerInternals;
  composer.onInit({ editor: quill });
  handlers.get('text-change')?.({ ops: [] }, null, 'api');
  (fixture.componentInstance as unknown as ComposerInternals).onSend();
  return { emitted, setText };
}

function mentionOps(count: number, offset = 0): ComposerOp[] {
  return Array.from({ length: count }, (_, index) => ({
    insert: { mention: { kind: ChatLinkKind.Machine, entityId: `m${index + offset}`, label: `M${index + offset}` } },
  }));
}

function limitSetup(heldCount: number): {
  show: ReturnType<typeof vi.fn>;
  insertEmbed: ReturnType<typeof vi.fn>;
  typeAt: () => void;
  holdOneMore: () => void;
  pick: () => void;
} {
  TestBed.configureTestingModule({ providers: [provideTranslateService()] });
  const fixture = TestBed.createComponent(ChatComposer);
  fixture.componentRef.setInput('mentionKinds', [ChatLinkKind.Machine]);
  const show = vi.fn();
  const insertEmbed = vi.fn();
  const handlers = new Map<string, (...args: unknown[]) => void>();
  const ops = mentionOps(heldCount);
  const quill = {
    root: document.createElement('div'),
    container: document.createElement('div'),
    keyboard: { addBinding: vi.fn(), bindings: { Enter: [() => true, () => false] } },
    on: (name: string, handler: (...args: unknown[]) => void) => handlers.set(name, handler),
    getContents: () => ({ ops: [...ops] }),
    getText: () => ' ',
    getBounds: () => ({ left: 0, top: 0, height: 10 }),
    deleteText: vi.fn(),
    insertEmbed,
    insertText: vi.fn(),
    setSelection: vi.fn(),
  };
  const host = document.createElement('div');
  const anchor = document.createElement('span');
  host.append(anchor);
  Object.assign(fixture.componentInstance, {
    _picker: () => ({ show, hide: vi.fn(), isOpen: () => false }),
    _anchor: () => ({ nativeElement: anchor }),
  });
  const composer = fixture.componentInstance as unknown as ComposerInternals;
  composer.onInit({ editor: quill });
  return {
    show,
    insertEmbed,
    typeAt: () => handlers.get('text-change')?.({ ops: [{ insert: '@' }] }, null, 'user'),
    holdOneMore: () => {
      ops.push(...mentionOps(1, ops.length));
      handlers.get('text-change')?.({ ops: [] }, null, 'api');
    },
    pick: () => composer.onPick({ kind: ChatLinkKind.Machine, entityId: 'new', label: 'New' }),
  };
}

function stopEmissions(detail: number): number {
  TestBed.configureTestingModule({ providers: [provideTranslateService()] });
  const fixture = TestBed.createComponent(ChatComposer);
  let count = 0;
  fixture.componentInstance.stopRequested.subscribe(() => count++);

  (fixture.componentInstance as unknown as ComposerInternals).onStop({ detail } as MouseEvent);

  return count;
}

describe('ChatComposer', { tags: ['Chat'] }, () => {
  it('textChange_WithAnAtSignBelowTheLimit_OpensThePicker', () => {
    const { show, typeAt } = limitSetup(CHAT_LINKS_MAX_COUNT - 1);

    typeAt();

    expect(show).toHaveBeenCalledTimes(1);
  });

  it('textChange_WithAnAtSignAtTheLimit_OpensNoPicker', () => {
    const { show, typeAt } = limitSetup(CHAT_LINKS_MAX_COUNT);

    typeAt();

    expect(show).not.toHaveBeenCalled();
  });

  it('onPick_WithTheLimitReached_InsertsNoMention', () => {
    const { insertEmbed, typeAt, holdOneMore, pick } = limitSetup(CHAT_LINKS_MAX_COUNT - 1);
    typeAt();
    holdOneMore();

    pick();

    expect(insertEmbed).not.toHaveBeenCalled();
  });

  it('onStop_WithTheSecondClickOfADoubleClick_EmitsNothing', () => {
    expect(stopEmissions(2)).toBe(0);
  });

  it('onStop_WithASingleClick_EmitsOnce', () => {
    expect(stopEmissions(1)).toBe(1);
  });

  it('onSend_WithATextAndAMention_EmitsTheMessageAndClearsTheEditor', () => {
    const ops: ComposerOp[] = [
      { insert: 'Fix ' },
      { insert: { mention: { kind: ChatLinkKind.Machine, entityId: 'm1', label: 'MTC-420' } } },
    ];

    const { emitted, setText } = setup(ops);

    expect(emitted).toEqual([composerSend(ops)]);
    expect(emitted[0].text).toBe(`Fix ${CHAT_LINK_PLACEHOLDER}`);
    expect(setText).toHaveBeenCalledWith('', 'api');
  });

  it('onSend_WithAnEmptyEditor_EmitsNothing', () => {
    const { emitted, setText } = setup([{ insert: '\n' }]);

    expect(emitted).toEqual([]);
    expect(setText).not.toHaveBeenCalled();
  });
});

describe('ChatComposer render', { tags: ['Chat'] }, () => {
  function renderedButtons(canStop: boolean): { stop: Element | null; send: Element | null } {
    TestBed.configureTestingModule({ providers: [provideTranslateService()] });
    const fixture = TestBed.createComponent(ChatComposer);
    fixture.componentRef.setInput('canStop', canStop);
    fixture.detectChanges();
    const element: HTMLElement = fixture.nativeElement;
    return {
      stop: element.querySelector('button[aria-label="CHAT.COMPOSER.STOP"]'),
      send: element.querySelector('button[aria-label="CHAT.COMPOSER.SEND"]'),
    };
  }

  it('composer_WhileThisTabSendsTheTurn_ShowsStopAndNoSend', () => {
    const { stop, send } = renderedButtons(true);

    expect(stop).not.toBeNull();
    expect(send).toBeNull();
  });

  it('composer_WhenNoTurnCanStop_ShowsSendAndNoStop', () => {
    const { stop, send } = renderedButtons(false);

    expect(send).not.toBeNull();
    expect(stop).toBeNull();
  });
});
