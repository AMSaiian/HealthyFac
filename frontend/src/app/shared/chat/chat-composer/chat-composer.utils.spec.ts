import { ChatLinkKind } from '@shared/chat/chat';
import {
  composerContent,
  type ComposerOp,
  composerSend,
  isCountShown,
  isDeliberateStopClick,
  type MentionValue,
  sendDisabledReason,
} from '@shared/chat/chat-composer/chat-composer.utils';
import { CHAT_LINK_PLACEHOLDER, CHAT_LINKS_MAX_COUNT, CHAT_TEXT_MAX_LENGTH } from '@shared/chat/chat-limits';

const IDLE = { isRunning: false, isStopping: false };

function mention(label: string, entityId: string, kind: string = ChatLinkKind.Machine): ComposerOp {
  const value: MentionValue = { kind, entityId, label };
  return { insert: { mention: value } };
}

describe('chat-composer.utils', { tags: ['Chat'] }, () => {
  it('sendDisabledReason_WithAnEmptyText_ReturnsTheEmptyReason', () => {
    expect(sendDisabledReason({ text: '  ', ...IDLE })).toBe('CHAT.COMPOSER.REASON_EMPTY');
  });

  it('sendDisabledReason_WithATextOverTheLimit_ReturnsTheTooLongReason', () => {
    const text = 'a'.repeat(CHAT_TEXT_MAX_LENGTH + 1);

    expect(sendDisabledReason({ text, ...IDLE })).toBe('CHAT.COMPOSER.REASON_TOO_LONG');
  });

  it('sendDisabledReason_WithATextAtTheLimit_ReturnsNull', () => {
    const text = 'a'.repeat(CHAT_TEXT_MAX_LENGTH);

    expect(sendDisabledReason({ text, ...IDLE })).toBeNull();
  });

  it('sendDisabledReason_WhileRunning_ReturnsTheRunningReason', () => {
    expect(sendDisabledReason({ text: 'Hi', isRunning: true, isStopping: false })).toBe('CHAT.COMPOSER.REASON_RUNNING');
  });

  it('sendDisabledReason_WhileStopping_ReturnsTheStoppingReason', () => {
    expect(sendDisabledReason({ text: 'Hi', isRunning: true, isStopping: true })).toBe('CHAT.COMPOSER.REASON_STOPPING');
  });

  it('isCountShown_BelowAndFromTheShare_ChangesAtTheShare', () => {
    expect([isCountShown(1599), isCountShown(1600)]).toEqual([false, true]);
  });

  it('isDeliberateStopClick_WithTheKeyboardAndTheFirstClick_ReturnsTrue', () => {
    expect([isDeliberateStopClick(0), isDeliberateStopClick(1)]).toEqual([true, true]);
  });

  it('isDeliberateStopClick_WithTheSecondAndThirdClick_ReturnsFalse', () => {
    expect([isDeliberateStopClick(2), isDeliberateStopClick(3)]).toEqual([false, false]);
  });

  it('composerSend_WithTwoMentions_PutsOnePlaceholderAndOneLinkForEach', () => {
    const result = composerSend([{ insert: 'Fix ' }, mention('A', 'a'), { insert: ' for ' }, mention('B', 'b')]);

    expect(result.text).toBe(`Fix ${CHAT_LINK_PLACEHOLDER} for ${CHAT_LINK_PLACEHOLDER}`);
    expect(result.links.map((link) => [link.entityId, link.position])).toEqual([
      ['a', 0],
      ['b', 1],
    ]);
  });

  it('composerSend_WithATypedPlaceholder_DropsIt', () => {
    const result = composerSend([{ insert: `a${CHAT_LINK_PLACEHOLDER}b` }]);

    expect(result).toEqual({ text: 'ab', links: [] });
  });

  it('composerSend_WithASecondMentionOfTheSameEntity_AddsItsLabelAsText', () => {
    const result = composerSend([mention('A', 'a'), { insert: ' ' }, mention('A', 'a')]);

    expect(result.text).toBe(`${CHAT_LINK_PLACEHOLDER} @A`);
    expect(result.links).toHaveLength(1);
  });

  it('composerSend_WithAnEleventhMention_AddsItsLabelAsText', () => {
    const ops = Array.from({ length: CHAT_LINKS_MAX_COUNT + 1 }, (_, index) => mention(`M${index}`, `id${index}`));

    const result = composerSend(ops);

    expect(result.links).toHaveLength(CHAT_LINKS_MAX_COUNT);
    expect(result.text.endsWith(`@M${CHAT_LINKS_MAX_COUNT}`)).toBe(true);
  });

  it('composerSend_WithoutTheMentionOfB_GivesNoLinkAndNoPlaceholderForB', () => {
    const result = composerSend([mention('A', 'a'), { insert: ' only' }]);

    expect(result.links.map((link) => link.entityId)).toEqual(['a']);
    expect(result.text.split(CHAT_LINK_PLACEHOLDER)).toHaveLength(2);
  });

  it('composerContent_AfterComposerSend_GivesTheSameTextAndLinks', () => {
    const sent = composerSend([
      { insert: 'Fix ' },
      mention('A', 'a'),
      { insert: ' for ' },
      mention('B', 'b', ChatLinkKind.Employee),
    ]);

    const again = composerSend(composerContent(sent.text, sent.links));

    expect(again).toEqual(sent);
  });

  it('composerContent_WithMorePlaceholdersThanLinks_GivesTheWholeTextAndNoChip', () => {
    const text = `a${CHAT_LINK_PLACEHOLDER}b${CHAT_LINK_PLACEHOLDER}c`;
    const links = [{ kind: ChatLinkKind.Machine, entityId: 'a', label: 'A', position: 0 }];

    expect(composerContent(text, links)).toEqual([{ insert: text }]);
  });

  it('composerSend_WithTextAMentionAndText_CountsTheChipAsOneCharacter', () => {
    const result = composerSend([{ insert: 'ab' }, mention('A', 'a'), { insert: 'c' }]);

    expect(result.text).toHaveLength(4);
  });

  it('composerSend_WithAnInvalidKind_AddsItsLabelAsText', () => {
    const result = composerSend([mention('A', 'a', 'unknown')]);

    expect(result).toEqual({ text: '@A', links: [] });
  });

  it('composerSend_WithAnEmptyEntityId_AddsItsLabelAsText', () => {
    const result = composerSend([mention('A', '')]);

    expect(result).toEqual({ text: '@A', links: [] });
  });
});
