import { Component, input, output } from '@angular/core';
import { RouterLink } from '@angular/router';
import { TranslatePipe } from '@ngx-translate/core';
import { ButtonDirective } from 'primeng/button';
import { Card } from 'primeng/card';
import { Divider } from 'primeng/divider';
import { Tooltip } from 'primeng/tooltip';

import { HomeCardId, type HomeCardView } from '@home/home.store.utils';

/** One card of the home carousel: a title, a text, the numbers of a module, and the buttons that open its pages. */
@Component({
  imports: [Card, Divider, ButtonDirective, Tooltip, RouterLink, TranslatePipe],
  host: { class: 'block h-full' },
  selector: 'hf-home-card',
  templateUrl: './home-card.html',
})
export class HomeCard {
  readonly card = input.required<HomeCardView>();
  readonly retry = output();
  protected readonly summaryFailedId = HomeCardId.SummaryFailed;
}
