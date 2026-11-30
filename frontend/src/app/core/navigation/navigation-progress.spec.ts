import { TestBed } from '@angular/core/testing';
import { NavigationEnd, NavigationStart, Router, type Event } from '@angular/router';
import { Subject } from 'rxjs';
import { LONG_WAIT_MS, NavigationProgress, SLOW_NAVIGATION_MS } from './navigation-progress.service';

describe('NavigationProgress', () => {
  let events: Subject<Event>;
  let progress: NavigationProgress;

  beforeEach(() => {
    vi.useFakeTimers();
    events = new Subject<Event>();
    TestBed.configureTestingModule({ providers: [{ provide: Router, useValue: { events } }] });
    progress = TestBed.inject(NavigationProgress);
  });
  afterEach(() => vi.useRealTimers());

  it('al arrancar muestra la carga hasta la primera navegación', () => {
    expect(progress.loading()).toBe(true);
    events.next(new NavigationEnd(1, '/', '/'));
    expect(progress.booted()).toBe(true);
    expect(progress.loading()).toBe(false);
  });

  it('una navegación rápida no muestra la carga (no parpadea)', () => {
    events.next(new NavigationEnd(1, '/', '/'));
    events.next(new NavigationStart(2, '/herramientas'));
    vi.advanceTimersByTime(SLOW_NAVIGATION_MS - 50);
    events.next(new NavigationEnd(2, '/herramientas', '/herramientas'));
    vi.advanceTimersByTime(LONG_WAIT_MS);
    expect(progress.loading()).toBe(false);
    expect(progress.longWait()).toBe(false);
  });

  it('una navegación lenta muestra la carga y, si sigue, avisa que el servidor despierta', () => {
    events.next(new NavigationEnd(1, '/', '/'));
    events.next(new NavigationStart(2, '/inicio'));
    vi.advanceTimersByTime(SLOW_NAVIGATION_MS);
    expect(progress.loading()).toBe(true);
    expect(progress.longWait()).toBe(false);
    vi.advanceTimersByTime(LONG_WAIT_MS);
    expect(progress.longWait()).toBe(true);
    events.next(new NavigationEnd(2, '/inicio', '/inicio'));
    expect(progress.loading()).toBe(false);
    expect(progress.longWait()).toBe(false);
  });
});
