import { Component, computed, inject, input, output } from '@angular/core';
import { toSignal } from '@angular/core/rxjs-interop';
import { TranslatePipe, TranslateService } from '@ngx-translate/core';
import type { MenuItem } from 'primeng/api';
import { ButtonDirective } from 'primeng/button';
import { Tooltip } from 'primeng/tooltip';

import { createRowMenu } from '@shared/grid/table/row-menu';
import { RowMenuPopup } from '@shared/grid/table/row-menu-popup/row-menu-popup';

const LABEL_KEYS = ['CHAT.RENAME.LABEL', 'CHAT.RENAME.TOOLTIP', 'ACTIONS.DELETE', 'CHAT.DELETE.CHAT'];

/** The button with the Rename and Delete menu of one chat. The chat list and the chat header both use it. */
@Component({
  imports: [ButtonDirective, RowMenuPopup, Tooltip, TranslatePipe],
  host: { class: 'contents' },
  selector: 'hf-chat-row-menu',
  templateUrl: './chat-row-menu.html',
})
export class ChatRowMenu {
  readonly chatId = input.required<string>();

  readonly renameRequested = output<string>();
  readonly deleteRequested = output<string>();
  /** Tells the host whether the menu is open, so it keeps the button shown. */
  readonly menuOpenChange = output<boolean>();

  protected readonly rowMenu = createRowMenu<string>();

  private readonly _labels = toSignal(inject(TranslateService).stream(LABEL_KEYS), {
    initialValue: {} as Record<string, string>,
  });

  protected readonly menuItems = computed<MenuItem[]>(() => [
    this.rowMenu.menuItem(
      {
        labelKey: 'CHAT.RENAME.LABEL',
        tooltipKey: 'CHAT.RENAME.TOOLTIP',
        icon: 'pi pi-pencil',
        onSelect: (chatId) => this.renameRequested.emit(chatId),
      },
      this._labels(),
    ),
    this.rowMenu.menuItem(
      {
        labelKey: 'ACTIONS.DELETE',
        tooltipKey: 'CHAT.DELETE.CHAT',
        icon: 'pi pi-trash',
        onSelect: (chatId) => this.deleteRequested.emit(chatId),
      },
      this._labels(),
    ),
  ]);

  protected open(event: Event, menu: RowMenuPopup): void {
    this.rowMenu.open(event, this.chatId(), menu);
    this.menuOpenChange.emit(true);
  }
}
