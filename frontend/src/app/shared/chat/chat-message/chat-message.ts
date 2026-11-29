import {
  afterRenderEffect,
  Component,
  computed,
  type ElementRef,
  input,
  output,
  signal,
  viewChild,
} from '@angular/core';
import { NgTemplateOutlet } from '@angular/common';
import { TranslatePipe } from '@ngx-translate/core';
import { Avatar } from 'primeng/avatar';
import { ButtonDirective } from 'primeng/button';
import { Tag } from 'primeng/tag';
import { Tooltip } from 'primeng/tooltip';

import {
  type ChatActivity,
  type ChatDraft,
  type ChatLink,
  type ChatMessage,
  ChatMessageRole,
  ChatMessageState,
} from '@shared/chat/chat';
import {
  chatDraftJumpOf,
  draftKindIcon,
  isClamped,
  isFooterShown,
  messageNoteKey,
  type MessageSegment,
  messageSegments,
  turnStatus,
} from '@shared/chat/chat-message/chat-message.utils';
import { RichTextView } from '@shared/rich-text/rich-text-view/rich-text-view';
import { ChatLinkTag } from '@shared/chat/chat-link-tag/chat-link-tag';
import { LocalDateTimePipe } from '@shared/time/local-date-time.pipe';

/** The path of the avatar of the assistant. It is the app icon. */
export const ASSISTANT_AVATAR = 'favicon.svg';

/** The path of the one avatar of every user. */
export const USER_AVATAR = 'images/avatars/user.svg';

/** One message of a chat: the assistant on the left, the user on the right. It reads no store. */
@Component({
  imports: [
    Avatar,
    ButtonDirective,
    ChatLinkTag,
    LocalDateTimePipe,
    NgTemplateOutlet,
    RichTextView,
    Tag,
    Tooltip,
    TranslatePipe,
  ],
  host: { class: 'flex min-w-0 flex-none' },
  selector: 'hf-chat-message',
  templateUrl: './chat-message.html',
})
export class ChatMessageView {
  readonly message = input.required<ChatMessage>();
  /** The HTML that grows while the turn streams. It replaces the stored HTML of a streaming message. */
  readonly streamingHtml = input<string | null>(null);
  readonly activity = input<ChatActivity | null>(null);
  readonly canDelete = input(false);
  readonly chatId = input<string | null>(null);
  readonly deleteRequested = output<ChatMessage>();
  readonly draftJumpRequested = output<ChatDraft>();

  protected readonly isExpanded = signal(false);
  /** Tells whether the clamped text hides lines. It follows the rendered text, so a narrow box also counts. */
  protected readonly isOverflowing = signal(false);
  protected readonly assistantAvatar = ASSISTANT_AVATAR;
  protected readonly userAvatar = USER_AVATAR;

  protected readonly isUser = computed(() => this.message().role === ChatMessageRole.User);
  protected readonly isStreaming = computed(() => this.message().state === ChatMessageState.Streaming);
  /** The HTML of an assistant message. An empty string means no text yet. */
  protected readonly html = computed(() => this.streamingHtml() ?? this.message().html ?? '');
  protected readonly noteKey = computed(() => messageNoteKey(this.message()));
  protected readonly status = computed(() => turnStatus(this.isStreaming(), this.html(), this.activity()));
  protected readonly isFooterShown = computed(() => isFooterShown(this.message()));
  protected readonly draftKindIcon = draftKindIcon;
  protected readonly segments = computed(() => messageSegments(this.message().text, this.message().links));

  private readonly _paragraph = viewChild<ElementRef<HTMLElement>>('paragraph');

  constructor() {
    afterRenderEffect((onCleanup) => {
      void this.html();
      const element = this._paragraph()?.nativeElement;
      if (element === undefined) {
        this.isOverflowing.set(false);
        return;
      }
      const measure = (): void => {
        if (!this.isExpanded()) {
          this.isOverflowing.set(isClamped(element.scrollHeight, element.clientHeight));
        }
      };
      measure();
      const observer = new ResizeObserver(measure);
      observer.observe(element);
      onCleanup(() => {
        observer.disconnect();
      });
    });
  }

  protected linkOf(segment: MessageSegment): ChatLink | null {
    return 'link' in segment ? segment.link : null;
  }

  protected hasDraftJump(draft: ChatDraft): boolean {
    const chatId = this.chatId();
    return chatId !== null && chatDraftJumpOf(draft, chatId) !== null;
  }

  protected toggleExpanded(): void {
    this.isExpanded.update((isExpanded) => !isExpanded);
  }
}
