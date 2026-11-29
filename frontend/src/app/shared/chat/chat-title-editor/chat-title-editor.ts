import { afterNextRender, Component, type ElementRef, input, linkedSignal, output, viewChild } from '@angular/core';
import { form, FormField, validateStandardSchema } from '@angular/forms/signals';
import { TranslatePipe } from '@ngx-translate/core';
import { InputText } from 'primeng/inputtext';

import {
  chatTitleEditorFormSchema,
  type ChatTitleEditorFormValue,
} from '@shared/chat/chat-title-editor/chat-title-editor-schema';
import {
  type ChatTitleEditEnd,
  renameDecision,
  type RenameTrigger,
} from '@shared/chat/chat-title-editor/chat-title-editor.utils';
import { isFieldInvalid } from '@shared/forms/field-state';

/** The inline editor of a chat title. Enter and a blur save a valid changed title. Escape cancels. */
@Component({
  imports: [FormField, InputText, TranslatePipe],
  host: { class: 'relative flex min-w-0 flex-1 flex-col' },
  selector: 'hf-chat-title-editor',
  templateUrl: './chat-title-editor.html',
})
export class ChatTitleEditor {
  readonly title = input.required<string>();

  readonly saved = output<string>();
  readonly cancelled = output();
  /** Fires once per edit, after `saved` or `cancelled`, with the way the edit ended. */
  readonly editEnded = output<ChatTitleEditEnd>();

  protected readonly model = linkedSignal<ChatTitleEditorFormValue>(() => ({ title: this.title() }));
  protected readonly renameForm = form(this.model, (path) => {
    validateStandardSchema(path, chatTitleEditorFormSchema);
  });

  private readonly _input = viewChild.required<ElementRef<HTMLInputElement>>('field');
  private _isDone = false;

  constructor() {
    afterNextRender(() => {
      const field = this._input().nativeElement;
      field.focus();
      field.select();
    });
  }

  protected isShown(): boolean {
    return isFieldInvalid({
      isInvalid: this.renameForm.title().invalid(),
      isTouched: this.renameForm.title().touched(),
    });
  }

  protected finish(trigger: RenameTrigger): void {
    if (this._isDone) {
      return;
    }
    const value = this.model().title;
    const decision = renameDecision(this.title(), value, trigger, this.renameForm().valid());
    if (decision === 'stay') {
      this.renameForm.title().markAsTouched();
      return;
    }
    this._isDone = true;
    if (decision === 'save') {
      this.saved.emit(value.trim());
    } else {
      this.cancelled.emit();
    }
    this.editEnded.emit(trigger);
  }

  /** Stops the Escape key here: it must not reach the drawer that holds the chat, which would close it. */
  protected cancel(event: Event): void {
    event.stopPropagation();
    if (this._isDone) {
      return;
    }
    this._isDone = true;
    this.cancelled.emit();
    this.editEnded.emit('escape');
  }
}
