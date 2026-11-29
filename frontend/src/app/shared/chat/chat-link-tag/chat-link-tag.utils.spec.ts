import { ChatLinkKind } from '@shared/chat/chat';
import { CHAT_LINK_TOKENS } from '@shared/theme/healthyfac-preset';
import { tokensBelowContrast } from '@shared/theme/testing/palette-contrast';

import { chatLinkClass, chatLinkIcon } from './chat-link-tag.utils';

describe('chat-link-tag.utils', { tags: ['Chat'] }, () => {
  it('chatLink_ForEveryKind_HasATokenAClassAndAnIcon', () => {
    const kinds = Object.values(ChatLinkKind);

    expect(Object.keys(CHAT_LINK_TOKENS).sort()).toEqual([...kinds].sort());
    expect(kinds.every((kind) => chatLinkClass(kind) === `hf-chat-link-${kind}`)).toBe(true);
    expect(kinds.every((kind) => chatLinkIcon(kind).startsWith('pi pi-'))).toBe(true);
  });

  it('chatLinkIcon_ForEveryKind_DiffersFromTheOtherKinds', () => {
    const icons = Object.values(ChatLinkKind).map((kind) => chatLinkIcon(kind));

    expect(new Set(icons).size).toBe(icons.length);
  });

  it('chatLinkTokens_AreDistinct', () => {
    const tokens = Object.values(CHAT_LINK_TOKENS);

    expect(new Set(tokens).size).toBe(tokens.length);
  });

  it('chatLinkTokens_WithWhiteText_PassTheContrast', () => {
    const belowContrast = tokensBelowContrast(Object.values(CHAT_LINK_TOKENS));

    expect(belowContrast).toEqual([]);
  });
});
