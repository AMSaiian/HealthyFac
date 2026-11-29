import Quill from 'quill';

import { isChatLinkKind, type MentionValue } from '@shared/chat/chat-composer/chat-composer.utils';
import { chatLinkClass, chatLinkIcon } from '@shared/chat/chat-link-tag/chat-link-tag.utils';

export const MENTION_BLOT_NAME = 'mention';
const MENTION_CLASS = 'hf-chat-mention';
const KIND_ATTRIBUTE = 'data-kind';
const ENTITY_ID_ATTRIBUTE = 'data-entity-id';
const LABEL_ATTRIBUTE = 'data-label';

interface EmbedConstructor {
  new (scroll: unknown, domNode: Node): { readonly domNode: HTMLElement; readonly contentNode: HTMLElement };
  create(value?: unknown): Node;
}

const Embed = Quill.import('blots/embed') as unknown as EmbedConstructor;

/**
 * A mention chip in the composer: one embed of length 1, so one Backspace removes the whole chip and the caret never
 * enters it. Its content node copies the markup of a PrimeNG `p-tag` (the classes `p-tag`, `p-component`,
 * `p-tag-icon`, and `p-tag-label`), so the PrimeNG tag CSS draws it, and it carries the kind class of the chat link
 * chip, so it has the same color. The value sits in data attributes.
 */
export class MentionBlot extends Embed {
  static blotName = MENTION_BLOT_NAME;
  static tagName = 'span';
  static className = MENTION_CLASS;

  static override create(value: MentionValue): Node {
    const node = super.create() as HTMLElement;
    node.setAttribute(KIND_ATTRIBUTE, value.kind);
    node.setAttribute(ENTITY_ID_ATTRIBUTE, value.entityId);
    node.setAttribute(LABEL_ATTRIBUTE, value.label);
    const icon = document.createElement('span');
    icon.className = `p-tag-icon ${isChatLinkKind(value.kind) ? chatLinkIcon(value.kind) : ''}`.trim();
    const label = document.createElement('span');
    label.className = 'p-tag-label';
    label.textContent = value.label;
    node.append(icon, label);
    return node;
  }

  static value(node: HTMLElement): MentionValue {
    return {
      kind: node.getAttribute(KIND_ATTRIBUTE) ?? '',
      entityId: node.getAttribute(ENTITY_ID_ATTRIBUTE) ?? '',
      label: node.getAttribute(LABEL_ATTRIBUTE) ?? '',
    };
  }

  constructor(scroll: unknown, domNode: Node) {
    super(scroll, domNode);
    const { kind } = MentionBlot.value(this.domNode);
    this.contentNode.classList.add('p-tag', 'p-component');
    if (isChatLinkKind(kind)) {
      this.contentNode.classList.add(chatLinkClass(kind));
    }
  }
}

let isRegistered = false;

/** Registers the blot once. Call it before the first composer editor is created. */
export function registerMentionBlot(): void {
  if (!isRegistered) {
    Quill.register(MentionBlot as never, true);
    isRegistered = true;
  }
}
