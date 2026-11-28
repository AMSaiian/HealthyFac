import {
  afterNextRender,
  Component,
  computed,
  ElementRef,
  inject,
  Injector,
  input,
  output,
  signal,
} from '@angular/core';
import { TranslatePipe } from '@ngx-translate/core';
import { Message } from 'primeng/message';

import {
  type Chat,
  type ChatDraft,
  type ChatLinkKind,
  type ChatMessage,
  type ChatRename,
  ChatState,
} from '@shared/chat/chat';
import { ChatComposer } from '@shared/chat/chat-composer/chat-composer';
import type { ChatComposerSend } from '@shared/chat/chat-composer/chat-composer.utils';
import type { MentionSearch } from '@shared/chat/mention-picker/mention-picker';
import type { MentionOption } from '@shared/chat/mention-picker/mention-picker.utils';
import { ChatMessageList } from '@shared/chat/chat-message-list/chat-message-list';
import { ChatRowMenu } from '@shared/chat/chat-row-menu/chat-row-menu';
import { ChatTitleEditor } from '@shared/chat/chat-title-editor/chat-title-editor';
import { type ChatTitleEditEnd, restoresFocus } from '@shared/chat/chat-title-editor/chat-title-editor.utils';
import type { RunningTurn } from '@shared/chat/chat.store.utils';

/** One chat: the title row, the messages, the blocked banner or the composer. It reads no store. */
@Component({
  imports: [ChatComposer, ChatMessageList, ChatRowMenu, ChatTitleEditor, Message, TranslatePipe],
  host: { class: 'flex min-h-0 min-w-0 flex-1 flex-col gap-2' },
  selector: 'hf-chat-view',
  templateUrl: './chat-view.html',
})
export class ChatView {
  readonly chat = input<Chat | null>(null);
  readonly messages = input.required<readonly ChatMessage[]>();
  readonly running = input<RunningTurn | null>(null);
  readonly isLoading = input.required<boolean>();
  readonly isLoadingOlder = input.required<boolean>();
  readonly hasMore = input.required<boolean>();
  readonly limit = input.required<number>();
  readonly isRunning = input(false);
  readonly isStopping = input(false);
  readonly canStop = input(false);
  readonly unsent = input<ChatComposerSend | null>(null);
  readonly hasLoaded = input.required<boolean>();
  readonly canWrite = input(false);
  readonly mentionKinds = input<readonly ChatLinkKind[]>([]);
  readonly mentionOptions = input<readonly MentionOption[]>([]);
  readonly isMentionLoading = input(false);

  readonly olderRequested = output();
  readonly sendRequested = output<ChatComposerSend>();
  readonly mentionSearchRequested = output<MentionSearch>();
  readonly stopRequested = output();
  readonly deleteMessageRequested = output<ChatMessage>();
  readonly renameRequested = output<ChatRename>();
  readonly deleteRequested = output<string>();
  readonly draftJumpRequested = output<ChatDraft>();

  /** Tells whether the user edits the title in the header. */
  protected readonly isRenaming = signal(false);
  protected readonly isBlocked = computed(() => this.chat()?.state === ChatState.Blocked);

  private readonly _host = inject<ElementRef<HTMLElement>>(ElementRef);
  private readonly _injector = inject(Injector);

  /** Gives the focus back to the menu button of the header after Enter or Escape. A blur keeps it where it went. */
  protected onTitleEnded(end: ChatTitleEditEnd): void {
    if (!restoresFocus(end)) {
      return;
    }
    afterNextRender(
      () => {
        this._host.nativeElement.querySelector<HTMLElement>('hf-chat-row-menu button')?.focus();
      },
      { injector: this._injector },
    );
  }

  protected onTitleSaved(chatId: string, title: string): void {
    this.isRenaming.set(false);
    this.renameRequested.emit({ chatId, title });
  }
}
