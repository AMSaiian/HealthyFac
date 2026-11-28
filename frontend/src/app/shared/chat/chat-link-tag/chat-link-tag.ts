import { Component, computed, input } from '@angular/core';
import { Tag } from 'primeng/tag';

import { type ChatLinkKind } from '@shared/chat/chat';
import { chatLinkClass, chatLinkIcon } from '@shared/chat/chat-link-tag/chat-link-tag.utils';

/** The chip of one linked entity: a solid tag in the color of its kind, with the kind icon before the label. */
@Component({
  imports: [Tag],
  host: { class: 'inline-flex' },
  selector: 'hf-chat-link-tag',
  templateUrl: './chat-link-tag.html',
})
export class ChatLinkTag {
  readonly kind = input.required<ChatLinkKind>();
  readonly label = input.required<string>();

  protected readonly tagClass = computed(() => chatLinkClass(this.kind()));
  protected readonly icon = computed(() => chatLinkIcon(this.kind()));
}
