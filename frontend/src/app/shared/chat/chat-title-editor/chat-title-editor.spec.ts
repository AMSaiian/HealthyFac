import { TestBed } from '@angular/core/testing';
import { provideTranslateService } from '@ngx-translate/core';

import { ChatTitleEditor } from '@shared/chat/chat-title-editor/chat-title-editor';

interface EditorInternals {
  cancel(event: Event): void;
}

describe('ChatTitleEditor', { tags: ['Chat'] }, () => {
  it('cancel_WithEscape_StopsThePropagationSoTheDrawerStaysOpen', () => {
    TestBed.configureTestingModule({ providers: [provideTranslateService()] });
    const fixture = TestBed.createComponent(ChatTitleEditor);
    fixture.componentRef.setInput('title', 'Old');
    const event = new KeyboardEvent('keydown', { key: 'Escape' });
    const stop = vi.spyOn(event, 'stopPropagation');

    (fixture.componentInstance as unknown as EditorInternals).cancel(event);

    expect(stop).toHaveBeenCalledOnce();
  });
});
