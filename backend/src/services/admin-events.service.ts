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

export interface AdminEventBusDiagnostics {
  transport: "process-local-event-emitter";
  multiInstanceSupported: false;
  activeListeners: number;
  emittedCount: number;
}

/**
 * Process-local event bus for immediate SSE snapshot pushes within a single
 * Node.js backend instance. Does NOT broadcast across horizontally scaled
 * instances; cross-instance updates rely on periodic PostgreSQL-backed SSE
 * snapshots and REST polling.
 */
class AdminEventsBus extends EventEmitter {
  private emittedCount = 0;

  public emitDomainEvent(type: AdminDomainEventType): void {
    this.emittedCount += 1;
    const event: AdminDomainEvent = {
      type,
      timestamp: new Date().toISOString(),
    };
    this.emit("domain-event", event);
  }

  public getDiagnostics(): AdminEventBusDiagnostics {
    return {
      transport: "process-local-event-emitter",
      multiInstanceSupported: false,
      activeListeners: this.listenerCount("domain-event"),
      emittedCount: this.emittedCount,
    };
  }
}

export const adminEventsBus = new AdminEventsBus();
adminEventsBus.setMaxListeners(100);
