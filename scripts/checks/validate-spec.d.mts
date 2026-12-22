export declare function validatePrivacyPayload(payload: unknown): string[];
export declare function validateUpstreamAction(action: unknown): string[];
export declare function validateStreamEvents(events: Array<Record<string, unknown>>): string[];
export declare function stripCodeComments(source: string): string;
export declare function extractSwiftStringCollection(source: string, identifier: string): string[] | null;
export declare function validateSwiftCatalogRegistry(swiftSource: string, catalog?: Record<string, unknown>): string[];
