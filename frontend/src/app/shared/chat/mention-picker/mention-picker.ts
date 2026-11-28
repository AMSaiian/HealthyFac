import {
  afterRenderEffect,
  Component,
  computed,
  type ElementRef,
  inject,
  input,
  output,
  signal,
  viewChild,
} from '@angular/core';
import { toSignal } from '@angular/core/rxjs-interop';
import { TranslatePipe, TranslateService } from '@ngx-translate/core';
import type { Observable } from 'rxjs';
import { ButtonDirective } from 'primeng/button';
import { IconField } from 'primeng/iconfield';
import { InputIcon } from 'primeng/inputicon';
import { InputText } from 'primeng/inputtext';
import { Listbox } from 'primeng/listbox';
import { Popover } from 'primeng/popover';
import { Skeleton } from 'primeng/skeleton';
import { Tooltip } from 'primeng/tooltip';

import { ChatLinkKind } from '@shared/chat/chat';
import { chatLinkColorVariable, chatLinkIcon } from '@shared/chat/chat-link-tag/chat-link-tag.utils';
import {
  availableOptions,
  type HeldMention,
  type MentionOption,
} from '@shared/chat/mention-picker/mention-picker.utils';
import { delayedLoading } from '@shared/loading/delayed-loading';

const KIND_LABEL_KEYS: Readonly<Record<ChatLinkKind, string>> = {
  [ChatLinkKind.Machine]: 'CHAT.MENTION.KINDS.MACHINE',
  [ChatLinkKind.MaintenanceCase]: 'CHAT.MENTION.KINDS.MAINTENANCE_CASE',
  [ChatLinkKind.File]: 'CHAT.MENTION.KINDS.FILE',
  [ChatLinkKind.Employee]: 'CHAT.MENTION.KINDS.EMPLOYEE',
  [ChatLinkKind.WorkOrder]: 'CHAT.MENTION.KINDS.WORK_ORDER',
};

/** The search that the picker asks for: one kind and the typed text. */
export interface MentionSearch {
  readonly kind: ChatLinkKind;
  readonly search: string;
}

/**
 * The popover of the `@` mention in two steps: the permitted kinds, then the search of one kind with a Back button.
 * It reads no store.
 */
@Component({
  imports: [ButtonDirective, IconField, InputIcon, InputText, Listbox, Popover, Skeleton, Tooltip, TranslatePipe],
  host: { class: 'contents' },
  selector: 'hf-mention-picker',
  templateUrl: './mention-picker.html',
})
export class MentionPicker {
  readonly kinds = input.required<readonly ChatLinkKind[]>();
  readonly options = input.required<readonly MentionOption[]>();
  /** The entities that the composer holds as chips. The results leave them out. */
  readonly held = input<readonly HeldMention[]>([]);
  readonly isLoading = input.required<boolean>();
  readonly picked = output<MentionOption>();
  readonly searchRequested = output<MentionSearch>();
  /** Fires after the popover closed, so the composer can give the focus back to the editor. */
  readonly closed = output<void>();
  /** Fires when the user closes the popover with Escape, so the composer takes the focus back. */
  readonly escaped = output<void>();

  /** The loading rows share one width. */
  protected readonly skeletonRows = [1, 2];
  /** The list fills the popover edge to edge: no frame of its own. */
  protected readonly listPt = {
    root: { class: 'border-0 rounded-none bg-transparent' },
    listContainer: { class: 'rounded-none' },
  };
  protected readonly selectedKind = signal<ChatLinkKind | null>(null);
  protected readonly showSkeleton = delayedLoading(this.isLoading);
  protected readonly kindRows = computed(() => {
    const labels = this._labels();
    return this.kinds().map((kind) => ({
      kind,
      label: labels?.[KIND_LABEL_KEYS[kind]] ?? '',
      icon: chatLinkIcon(kind),
      color: chatLinkColorVariable(kind),
    }));
  });
  protected readonly results = computed(() => [...availableOptions(this.options(), this.held())]);
  protected readonly selectedLabelKey = computed(() => {
    const kind = this.selectedKind();
    return kind === null ? '' : KIND_LABEL_KEYS[kind];
  });

  private readonly _translate = inject(TranslateService);
  private readonly _labels = toSignal(
    this._translate.stream(Object.values(KIND_LABEL_KEYS)) as Observable<Record<string, string>>,
  );
  private _isFocusKindsPending = false;
  private readonly _popover = viewChild.required(Popover);
  private readonly _search = viewChild<ElementRef<HTMLInputElement>>('search');

  constructor() {
    afterRenderEffect(() => {
      void this.results();
      void this.showSkeleton();
      void this.selectedKind();
      const popover = this._popover();
      if (!popover.overlayVisible()) {
        return;
      }
      popover.container?.classList.remove('p-popover-flipped');
      popover.container?.removeAttribute('data-p-popover-flipped');
      popover.align();
      if (this._search() !== undefined) {
        this._search()?.nativeElement.focus();
      } else if (this._isFocusKindsPending) {
        this._isFocusKindsPending = false;
        popover.container?.querySelector<HTMLElement>('ul')?.focus();
      }
    });
  }

  /** Opens the popover under the target, on the step of the kinds. */
  show(event: Event, target: HTMLElement): void {
    this.selectedKind.set(null);
    this._popover().show(event, target);
  }

  isOpen(): boolean {
    return this._popover().overlayVisible();
  }

  hide(): void {
    this._popover().hide();
  }

  /** Closes only the popover: the Escape key must not reach the drawer that holds the composer. */
  protected onEscape(event: Event): void {
    event.stopPropagation();
    this.escaped.emit();
    this.hide();
  }

  protected onKindPick(row: { readonly kind: ChatLinkKind } | null): void {
    if (row === null) {
      return;
    }
    this.selectedKind.set(row.kind);
    this.searchRequested.emit({ kind: row.kind, search: '' });
  }

  protected onBack(): void {
    this._isFocusKindsPending = true;
    this.selectedKind.set(null);
  }

  protected onSearch(search: string): void {
    const kind = this.selectedKind();
    if (kind !== null) {
      this.searchRequested.emit({ kind, search });
    }
  }

  protected onPick(option: MentionOption | null): void {
    if (option !== null) {
      this.picked.emit(option);
    }
  }
}
