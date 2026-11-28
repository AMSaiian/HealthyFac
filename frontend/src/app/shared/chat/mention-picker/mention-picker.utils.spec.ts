import { ChatLinkKind } from '@shared/chat/chat';
import {
  availableOptions,
  caseLabel,
  mentionKinds,
  type MentionOption,
} from '@shared/chat/mention-picker/mention-picker.utils';

function option(kind: ChatLinkKind, entityId: string): MentionOption {
  return { kind, entityId, label: entityId };
}

describe('mention-picker.utils', { tags: ['Chat'] }, () => {
  it('mentionKinds_WithAWorkerSet_OmitsTheEmployeeKind', () => {
    const held = new Set(['machines:read', 'cases:read', 'files:read', 'work-orders:read']);

    const kinds = mentionKinds((permission) => held.has(permission));

    expect(kinds).toEqual([
      ChatLinkKind.Machine,
      ChatLinkKind.MaintenanceCase,
      ChatLinkKind.File,
      ChatLinkKind.WorkOrder,
    ]);
  });

  it('mentionKinds_WithNoPermission_IsEmpty', () => {
    expect(mentionKinds(() => false)).toEqual([]);
  });

  it('caseLabel_WithAMachineAndADate_JoinsThem', () => {
    expect(caseLabel('Pump 3', '2026-11-26')).toBe('Pump 3 2026-11-26');
  });

  it('availableOptions_WithAHeldOption_DropsItAndKeepsTheOthers', () => {
    const options = [option(ChatLinkKind.Machine, 'a'), option(ChatLinkKind.Machine, 'b')];

    const result = availableOptions(options, [{ kind: ChatLinkKind.Machine, entityId: 'a' }]);

    expect(result.map((item) => item.entityId)).toEqual(['b']);
  });

  it('availableOptions_WithTheSameIdOfAnotherKind_KeepsIt', () => {
    const options = [option(ChatLinkKind.Employee, 'a')];

    const result = availableOptions(options, [{ kind: ChatLinkKind.Machine, entityId: 'a' }]);

    expect(result).toHaveLength(1);
  });
});
