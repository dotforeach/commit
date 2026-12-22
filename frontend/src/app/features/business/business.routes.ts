import type { Routes } from '@angular/router';
import { DATE_PROVIDERS } from '../../core/dates/date-providers';
import { BusinessPage } from './business-page';
import { DocumentView } from './document-view';

export const BUSINESS_ROUTES: Routes = [
  { path: '', providers: DATE_PROVIDERS, component: BusinessPage },
  { path: ':id', providers: DATE_PROVIDERS, component: DocumentView },
];
