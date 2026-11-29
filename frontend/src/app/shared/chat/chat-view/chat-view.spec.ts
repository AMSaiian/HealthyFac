import { ApplicationRef } from '@angular/core';
import { TestBed } from '@angular/core/testing';
import { provideTranslateService } from '@ngx-translate/core';

import { ChatView } from '@shared/chat/chat-view/chat-view';
import type { ChatTitleEditEnd } from '@shared/chat/chat-title-editor/chat-title-editor.utils';

interface ChatViewInternals {
  onTitleEnded(end: ChatTitleEditEnd): void;
}

async function endTitleEdit(end: ChatTitleEditEnd): Promise<boolean> {
  TestBed.configureTestingModule({ providers: [provideTranslateService()] });
  TestBed.overrideComponent(ChatView, { set: { template: '', imports: [], templateUrl: undefined } });
  const fixture = TestBed.createComponent(ChatView);
  const menu = document.createElement('hf-chat-row-menu');
  const button = document.createElement('button');
  menu.appendChild(button);
  fixture.nativeElement.appendChild(menu);
  document.body.appendChild(fixture.nativeElement);

  (fixture.componentInstance as unknown as ChatViewInternals).onTitleEnded(end);
  TestBed.inject(ApplicationRef).tick();

  const isFocused = document.activeElement === button;
  fixture.nativeElement.remove();
  return isFocused;
}

describe('ChatView title edit', { tags: ['Chat'] }, () => {
  it.each(['enter', 'escape'] as const)('onTitleEnded_AfterEnterOrEscape_FocusesTheMenuButton (%s)', async (end) => {
    const isFocused = await endTitleEdit(end);

    expect(isFocused).toBe(true);
  });

  it('onTitleEnded_AfterABlur_KeepsTheFocusWhereItIs', async () => {
    const isFocused = await endTitleEdit('blur');

    expect(isFocused).toBe(false);
  });
});
