import { Component, computed, inject, signal } from '@angular/core';
import { MatButtonModule } from '@angular/material/button';
import { MatChipsModule } from '@angular/material/chips';
import { MatIconModule } from '@angular/material/icon';
import { RouterLink } from '@angular/router';
import { TranslocoDirective } from '@jsverse/transloco';
import { LEVELS, TOPICS, readingMinutes, type Level, type Topic } from './article.model';
import { ARTICLES } from './articles';
import { TIPS } from './tips';
import { LearningProgress } from './learning-progress.service';

/** "Aprendé": artículos de educación financiera, públicos (no hace falta cuenta). */
@Component({
  selector: 'app-learn-page',
  imports: [RouterLink, TranslocoDirective, MatButtonModule, MatChipsModule, MatIconModule],
  templateUrl: './learn-page.html',
  styleUrl: './learn.scss',
})
export class LearnPage {
  readonly topics = TOPICS;
  readonly levels = LEVELS;
  readonly topic = signal<Topic | null>(null);
  readonly level = signal<Level | null>(null);
  readonly minutes = readingMinutes;
  readonly progress = inject(LearningProgress);
  /** Completados (quiz aprobado) sobre el total, en general y por tema. */
  readonly totals = computed(() => {
    const done = this.progress.completed();
    const count = (list: typeof ARTICLES) => ({ done: list.filter((a) => done.has(a.slug)).length, total: list.length });
    return {
      all: count(ARTICLES),
      byTopic: Object.fromEntries(this.topics.map((t) => [t, count(ARTICLES.filter((a) => a.topic === t))])) as Record<Topic, { done: number; total: number }>,
    };
  });
  readonly percent = computed(() => {
    const { done, total } = this.totals().all;
    return total ? Math.round((done / total) * 100) : 0;
  });
  /** Consejos rápidos del tema elegido (o de todos), agrupados por tema. */
  readonly tipGroups = computed(() => (this.topic() ? [this.topic()!] : this.topics).map((topic) => ({ topic, tips: TIPS[topic] })));
  readonly articles = computed(() => ARTICLES.filter((a) => (this.topic() === null || a.topic === this.topic()) && (this.level() === null || a.level === this.level())));
}
