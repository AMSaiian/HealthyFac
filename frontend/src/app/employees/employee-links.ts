/** The route of the employees page. */
export const EMPLOYEES_PATH = '/employees';

/** Builds the route of the own schedule of an employee. */
export function ownSchedulePath(employeeId: string): string {
  return `${EMPLOYEES_PATH}/${encodeURIComponent(employeeId)}/schedule`;
}
