import { ChatLinkKind } from '@shared/chat/chat';

const LINK_ICONS: Readonly<Record<ChatLinkKind, string>> = {
  [ChatLinkKind.Machine]: 'pi pi-cog',
  [ChatLinkKind.MaintenanceCase]: 'pi pi-wrench',
  [ChatLinkKind.File]: 'pi pi-folder',
  [ChatLinkKind.Employee]: 'pi pi-users',
  [ChatLinkKind.WorkOrder]: 'pi pi-clipboard',
};

/** The icon of a link kind, before the label of the chip. */
export function chatLinkIcon(kind: ChatLinkKind): string {
  return LINK_ICONS[kind];
}

/** The CSS variable of the color of a link kind (the preset token `chatLink`). */
export function chatLinkColorVariable(kind: ChatLinkKind): string {
  return `var(--p-chat-link-${kind.replaceAll(/[A-Z]/g, (letter) => `-${letter.toLowerCase()}`)})`;
}

/** The CSS class of a link kind. `styles.css` sets the color token of each class. */
export function chatLinkClass(kind: ChatLinkKind): string {
  return `hf-chat-link-${kind}`;
}
