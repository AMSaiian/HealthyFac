import {
  afterNextRender,
  Component,
  computed,
  DestroyRef,
  effect,
  ElementRef,
  inject,
  Injector,
  input,
  output,
  signal,
  viewChild,
} from '@angular/core';
import { RouterLink } from '@angular/router';
import { Scroller, type ScrollerLazyLoadEvent } from 'primeng/scroller';
import { Skeleton } from 'primeng/skeleton';

import { ASSISTANT_PATH } from '@assistant/assistant-paths';
import { isMenuShown, listSlots, needsNextPage } from '@assistant/chat-list/chat-list.utils';
import type { ChatListItem, ChatRename } from '@shared/chat/chat';
import { ChatRowMenu } from '@shared/chat/chat-row-menu/chat-row-menu';
import { ChatTitleEditor } from '@shared/chat/chat-title-editor/chat-title-editor';
import { type ChatTitleEditEnd, restoresFocus } from '@shared/chat/chat-title-editor/chat-title-editor.utils';
import { isEmptyResult } from '@shared/grid/table/grid-display';
import { EmptyState } from '@shared/loading/empty-state/empty-state';
import { delayedLoading } from '@shared/loading/delayed-loading';

/** The height of one row of the list in pixels. The lazy scroller needs a fixed size. */
export const CHAT_ROW_HEIGHT = 40;

@Component({
  imports: [ChatRowMenu, ChatTitleEditor, EmptyState, RouterLink, Scroller, Skeleton],
  host: { class: 'flex h-full min-h-0 min-w-0 flex-1 flex-col' },
  selector: 'hf-chat-list',
  templateUrl: './chat-list.html',
})
export class ChatList {
  readonly items = input.required<readonly ChatListItem[]>();
  readonly hasMore = input.required<boolean>();
  readonly isLoading = input.required<boolean>();
  readonly isLoadingNext = input.required<boolean>();
  readonly hasLoaded = input.required<boolean>();
  readonly limit = input.required<number>();
  readonly selectedId = input<string | null>(null);
  readonly canWrite = input(false);
  readonly nextPageRequested = output();
  readonly renameRequested = output<ChatRename>();
  readonly deleteRequested = output<string>();

  protected readonly rowHeight = CHAT_ROW_HEIGHT;
  /** The row whose title the user edits. */
  protected readonly editingId = signal<string | null>(null);
  /** The row whose menu is open. */
  protected readonly menuRowId = signal<string | null>(null);
  protected readonly assistantPath = ASSISTANT_PATH;
  protected readonly showSkeleton = delayedLoading(computed(() => this.isLoading() || this.isLoadingNext()));
  protected readonly slots = computed(() => listSlots(this.items(), this.hasMore(), this.isLoading(), this.limit()));
  protected readonly showEmpty = computed(() =>
    isEmptyResult({ rows: this.items(), isLoading: this.isLoading(), hasLoaded: this.hasLoaded() }),
  );

  private readonly _scroller = viewChild(Scroller);
  private readonly _host = inject<ElementRef<HTMLElement>>(ElementRef);
  private readonly _destroyRef = inject(DestroyRef);
  private readonly _injector = inject(Injector);

  constructor() {
    effect(() => {
      void this.slots();
      this._scroller()?.init();
    });
    afterNextRender(() => {
      const observer = new ResizeObserver(() => this._scroller()?.init());
      observer.observe(this._host.nativeElement);
      this._destroyRef.onDestroy(() => observer.disconnect());
    });
  }

  protected isMenuShown(rowId: string): boolean {
    return isMenuShown(rowId, this.selectedId(), this.menuRowId());
  }

  protected onSaved(chatId: string, title: string): void {
    this.editingId.set(null);
    this.renameRequested.emit({ chatId, title });
  }

  /** Gives the focus back to the link of the row after Enter or Escape. A blur keeps it where the user moved it. */
  protected onEditEnded(chatId: string, end: ChatTitleEditEnd): void {
    this.editingId.set(null);
    if (!restoresFocus(end)) {
      return;
    }
    afterNextRender(
      () => {
        this._host.nativeElement.querySelector<HTMLElement>(`[data-chat-row="${chatId}"] a`)?.focus();
      },
      { injector: this._injector },
    );
  }

  protected onLazyLoad(event: ScrollerLazyLoadEvent): void {
    if (this.hasMore() && needsNextPage(event.last, this.items().length)) {
      this.nextPageRequested.emit();
    }
  }
}
