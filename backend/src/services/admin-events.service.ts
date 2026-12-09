import { EventEmitter } from "events";

export type AdminDomainEventType =
  | "USER_REGISTERED"
  | "USER_LOGIN"
  | "USER_LOGOUT"
  | "PRESENCE_CHANGED"
  | "DOCUMENT_CHANGED"
  | "AI_USAGE_CHANGED"
  | "PAYMENT_CHANGED"
  | "SUBSCRIPTION_CHANGED"
  | "SUPPORT_TICKET_CHANGED"
  | "ADMIN_ACTIVITY";

export interface AdminDomainEvent {
  type: AdminDomainEventType;
  timestamp: string;
}

class AdminEventsBus extends EventEmitter {
  public emitDomainEvent(type: AdminDomainEventType): void {
    const event: AdminDomainEvent = {
      type,
      timestamp: new Date().toISOString(),
    };
    this.emit("domain-event", event);
  }
}

export const adminEventsBus = new AdminEventsBus();
adminEventsBus.setMaxListeners(100);
