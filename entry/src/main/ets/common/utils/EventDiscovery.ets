import { Event } from '../../model/Event';
import { EventItem } from '../../model/EventItem';
import { EventPresentation } from './EventPresentation';
import { SchoolDiscoveryChannel, SchoolDiscoveryPolicy } from './SchoolDiscoveryPolicy';

export class EventDiscoveryEntry {
  public event: Event;
  public title: string;
  public sport: string;
  public sportLabel: string;
  public dates: string;
  public deadline: string;
  public demo: boolean;
  public searchText: string;

  constructor(event: Event, items: Array<EventItem>) {
    this.event = event;
    this.title = EventPresentation.displayName(event);
    this.sport = EventPresentation.sportKind(event, items);
    this.sportLabel = EventPresentation.sportLabel(this.sport);
    this.dates = EventPresentation.dateRange(event);
    this.deadline = EventPresentation.deadlineLabel(event);
    this.demo = EventPresentation.isDemo(event);
    this.searchText = [this.title, event.hostSchool, this.sportLabel,
      ...items.map((item: EventItem): string => item.name)].join(' ').toLocaleLowerCase();
  }
}

export interface EventDiscoveryQuery {
  school: string;
  channel: SchoolDiscoveryChannel;
  sport: string;
  status: string;
  text: string;
}

/** 所有筛选共同作用于真实赛事，搜索项目名也能返回对应赛事。 */
export class EventDiscovery {
  public static filter(entries: Array<EventDiscoveryEntry>, query: EventDiscoveryQuery): Array<EventDiscoveryEntry> {
    const terms: Array<string> = query.text.trim().toLocaleLowerCase().split(/\s+/)
      .filter((term: string): boolean => term.length > 0);
    return entries.filter((entry: EventDiscoveryEntry): boolean => {
      return SchoolDiscoveryPolicy.matches(entry.event, query.school, query.channel) &&
        (query.sport === '' || entry.sport === query.sport) &&
        (query.status === '' || entry.event.status === query.status) &&
        terms.every((term: string): boolean => entry.searchText.includes(term));
    });
  }
}
