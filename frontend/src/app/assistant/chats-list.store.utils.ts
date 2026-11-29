/** The number of chats that one page of the list loads. */
export const CHATS_PAGE_SIZE = 20;

/**
 * Builds the rule that decides when the chat list reloads. The list reloads once when a turn ended (the ended count
 * changed) or when the list became stale (a chat it shows does not exist), so the title and the order show. A rename
 * and a delete change one row in place and need no reload.
 * @param initialEndedCount The ended count when the host opens.
 * @param initialStaleCount The stale count when the host opens.
 * @returns A function that takes the current values and tells whether the list must reload.
 */
export function createListReloadRule(
  initialEndedCount: number,
  initialStaleCount: number,
): (endedCount: number, staleCount: number) => boolean {
  let seenEndedCount = initialEndedCount;
  let seenStaleCount = initialStaleCount;

  return (endedCount, staleCount) => {
    const isChanged = endedCount !== seenEndedCount || staleCount !== seenStaleCount;
    seenEndedCount = endedCount;
    seenStaleCount = staleCount;

    return isChanged;
  };
}
