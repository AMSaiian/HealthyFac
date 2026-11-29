import {
  Component,
  computed,
  effect,
  type ElementRef,
  inject,
  input,
  output,
  signal,
  untracked,
  viewChild,
} from '@angular/core';
import { toSignal } from '@angular/core/rxjs-interop';
import { TranslatePipe, TranslateService } from '@ngx-translate/core';
import { ButtonDirective } from 'primeng/button';

import { Editor, type EditorInitEvent } from 'primeng/editor';
import { Tag } from 'primeng/tag';
import { Tooltip } from 'primeng/tooltip';
import type Quill from 'quill';

import type { ChatLinkKind } from '@shared/chat/chat';
import {
  type ChatComposerSend,
  composerContent,
  type ComposerOp,
  composerSend,
  isCountShown,
  isDeliberateStopClick,
  sendDisabledReason,
} from '@shared/chat/chat-composer/chat-composer.utils';
import { MENTION_BLOT_NAME, registerMentionBlot } from '@shared/chat/chat-composer/mention-blot';
import { CHAT_LINKS_MAX_COUNT, CHAT_TEXT_MAX_LENGTH } from '@shared/chat/chat-limits';
import { MentionPicker, type MentionSearch } from '@shared/chat/mention-picker/mention-picker';
import type { MentionOption } from '@shared/chat/mention-picker/mention-picker.utils';

interface DeltaOp {
  readonly retain?: number;
  readonly insert?: unknown;
}

registerMentionBlot();

/** The box for a new message with Send, Stop, and the `@` mentions. It reads no store. */
@Component({
  // eslint-disable-next-line @typescript-eslint/no-deprecated -- PrimeNG Editor stays until a free replacement is chosen (user decision 2026-11-04).
  imports: [ButtonDirective, Editor, MentionPicker, Tag, Tooltip, TranslatePipe],
  host: { class: 'flex flex-none flex-col gap-1' },
  selector: 'hf-chat-composer',
  templateUrl: './chat-composer.html',
})
export class ChatComposer {
  readonly isRunning = input(false);
  readonly isStopping = input(false);
  /** Tells whether this tab sends the open turn, so Stop can abort it. */
  readonly canStop = input(false);
  /** The message of a failed send. The editor takes it back when it is empty. */
  readonly unsent = input<ChatComposerSend | null>(null);
  readonly mentionKinds = input<readonly ChatLinkKind[]>([]);
  readonly mentionOptions = input<readonly MentionOption[]>([]);
  readonly isMentionLoading = input(false);

  readonly sendRequested = output<ChatComposerSend>();
  readonly stopRequested = output<void>();
  readonly mentionSearchRequested = output<MentionSearch>();

  protected readonly maxLength = CHAT_TEXT_MAX_LENGTH;
  protected readonly ops = signal<readonly ComposerOp[]>([]);
  protected readonly message = computed(() => composerSend(this.ops()));
  protected readonly heldMentions = computed(() =>
    this.message().links.map(({ kind, entityId }) => ({ kind, entityId })),
  );
  protected readonly disabledReason = computed(() =>
    sendDisabledReason({
      text: this.message().text,
      isRunning: this.isRunning(),
      isStopping: this.isStopping(),
    }),
  );
  protected readonly length = computed(() => this.message().text.length);
  protected readonly showCount = computed(() => isCountShown(this.length()));
  protected readonly modules = { toolbar: false };

  private readonly _label = toSignal(inject(TranslateService).stream('CHAT.COMPOSER.PLACEHOLDER'));
  private readonly _picker = viewChild.required(MentionPicker);
  private readonly _anchor = viewChild.required<ElementRef<HTMLElement>>('anchor');
  private readonly _quill = signal<Quill | null>(null);
  private _atIndex: number | null = null;
  private _caretAfterPick: number | null = null;
  private _isFocusReturned = false;

  constructor() {
    effect(() => {
      this._quill()?.root.setAttribute('aria-label', this._label() ?? '');
    });
    effect(() => {
      const unsent = this.unsent();
      const quill = this._quill();
      if (unsent === null || quill === null) {
        return;
      }
      untracked(() => {
        if (this.message().text === '') {
          quill.setContents(composerContent(unsent.text, unsent.links) as never, 'api');
          this.ops.set(quill.getContents().ops as ComposerOp[]);
        }
      });
    });
  }

  protected onInit(event: EditorInitEvent): void {
    const quill = event.editor as Quill;
    this._quill.set(quill);
    quill.root.setAttribute('role', 'textbox');
    quill.root.setAttribute('aria-multiline', 'true');
    quill.keyboard.addBinding({ key: 'Enter', shiftKey: false }, () => {
      this.onSend();
      return false;
    });
    const enterBindings = quill.keyboard.bindings['Enter'];
    enterBindings.unshift(enterBindings.pop()!);
    quill.root.addEventListener('keydown', (event) => {
      if (event.key === 'Escape' && this._picker().isOpen()) {
        event.stopPropagation();
        this._isFocusReturned = true;
        this._picker().hide();
      }
    });
    quill.on('text-change', (change, _old, source) => {
      this.ops.set(quill.getContents().ops as ComposerOp[]);
      if (source === 'user') {
        this._openPickerForAt(quill, change.ops as readonly DeltaOp[]);
      }
    });
  }

  protected onPick(option: MentionOption): void {
    const quill = this._quill();
    const index = this._atIndex;
    this._isFocusReturned = true;
    this._picker().hide();
    this._atIndex = null;
    if (quill === null || index === null || this.message().links.length >= CHAT_LINKS_MAX_COUNT) {
      return;
    }
    quill.deleteText(index, 1, 'user');
    quill.insertEmbed(
      index,
      MENTION_BLOT_NAME,
      { kind: option.kind, entityId: option.entityId, label: option.label },
      'user',
    );
    quill.insertText(index + 1, ' ', 'user');
    this._caretAfterPick = index + 2;
    quill.setSelection(index + 2, 0, 'user');
  }

  protected onPickerEscaped(): void {
    this._isFocusReturned = true;
  }

  /** Gives the focus back to the editor only after a pick or Escape; a click elsewhere keeps its own focus. */
  protected onPickerClosed(): void {
    const caret = this._caretAfterPick;
    this._caretAfterPick = null;
    if (!this._isFocusReturned) {
      return;
    }
    this._isFocusReturned = false;
    this._quill()?.focus();
    if (caret !== null) {
      this._quill()?.setSelection(caret, 0, 'user');
    }
  }

  protected onStop(event: MouseEvent): void {
    if (isDeliberateStopClick(event.detail)) {
      this.stopRequested.emit();
    }
  }

  protected onSend(): void {
    if (this.disabledReason() !== null) {
      return;
    }
    this.sendRequested.emit(this.message());
    this._quill()?.setText('', 'api');
    this.ops.set([]);
  }

  private _openPickerForAt(quill: Quill, change: readonly DeltaOp[]): void {
    let index = 0;
    for (const op of change) {
      if (op.retain !== undefined) {
        index += op.retain;
      } else if (op.insert === '@') {
        this._showPicker(quill, index);
        return;
      }
    }
  }

  private _showPicker(quill: Quill, index: number): void {
    const before = index === 0 ? ' ' : quill.getText(index - 1, 1);
    const isFull = this.message().links.length >= CHAT_LINKS_MAX_COUNT;
    if (!/\s/.test(before) || isFull || this.mentionKinds().length === 0) {
      return;
    }
    this._atIndex = index;
    const bounds = quill.getBounds(index);
    const anchor = this._anchor().nativeElement;
    const wrapper = anchor.parentElement!.getBoundingClientRect();
    const container = quill.container.getBoundingClientRect();
    if (bounds !== null) {
      anchor.style.left = `${container.left - wrapper.left + bounds.left}px`;
      anchor.style.top = `${container.top - wrapper.top + bounds.top}px`;
      anchor.style.height = `${bounds.height}px`;
    }
    this._picker().show(new Event('mention'), anchor);
  }
}
