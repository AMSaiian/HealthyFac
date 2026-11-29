import { ChatLinkKind } from '@shared/chat/chat';
import { Permission } from '@shared/security/permissions';

/** One entity that a mention can name: the kind, the ID, and the label that the text and the chip show. */
export interface MentionOption {
  readonly kind: ChatLinkKind;
  readonly entityId: string;
  readonly label: string;
}

const MENTION_KIND_PERMISSIONS: readonly (readonly [ChatLinkKind, Permission])[] = [
  [ChatLinkKind.Machine, Permission.MachinesRead],
  [ChatLinkKind.MaintenanceCase, Permission.CasesRead],
  [ChatLinkKind.File, Permission.FilesRead],
  [ChatLinkKind.Employee, Permission.EmployeesRead],
  [ChatLinkKind.WorkOrder, Permission.WorkOrdersRead],
];

/** The kinds that a user may mention: the kinds whose read permission the user holds, in a fixed order. */
export function mentionKinds(hasPermission: (permission: Permission) => boolean): readonly ChatLinkKind[] {
  return MENTION_KIND_PERMISSIONS.filter(([, permission]) => hasPermission(permission)).map(([kind]) => kind);
}

/** The label of a case: the machine name and the opening date. */
export function caseLabel(machineName: string, openedAtText: string): string {
  return `${machineName} ${openedAtText}`;
}

/** The kind and the ID of an entity that the composer holds as a chip. */
export interface HeldMention {
  readonly kind: ChatLinkKind;
  readonly entityId: string;
}

/** Drops the options that the composer already holds as chips. */
export function availableOptions(
  options: readonly MentionOption[],
  held: readonly HeldMention[],
): readonly MentionOption[] {
  return options.filter(
    (option) => !held.some((chip) => chip.kind === option.kind && chip.entityId === option.entityId),
  );
}
