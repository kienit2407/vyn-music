#import <Foundation/Foundation.h>
#import <Security/Security.h>
#include <stdint.h>
#include <string.h>

// Dedicated namespace, not shared with OAuth credentials or synced via iCloud.
static NSString *const LinkService = @"dev.ytmrs.mobile.vyn-link.v1";

static BOOL validID(const uint8_t *id) {
    if (!id) return NO;
    for (size_t i = 0; i < 16; ++i)
        if (!((id[i] >= '0' && id[i] <= '9') || (id[i] >= 'a' && id[i] <= 'f'))) return NO;
    return YES;
}
static NSDictionary *query(const uint8_t *peer) {
    NSString *account = [[NSString alloc] initWithBytes:peer length:16 encoding:NSASCIIStringEncoding];
    return @{ (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
              (__bridge id)kSecAttrService: LinkService,
              (__bridge id)kSecAttrAccount: account,
              (__bridge id)kSecAttrSynchronizable: @NO };
}
int vyn_link_vault_load(const uint8_t *peer, uint8_t *record) {
    @autoreleasepool {
        if (!validID(peer) || !record) return 0;
        NSMutableDictionary *q = [query(peer) mutableCopy];
        q[(__bridge id)kSecReturnData] = @YES;
        q[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
        CFTypeRef result = NULL;
        if (SecItemCopyMatching((__bridge CFDictionaryRef)q, &result) != errSecSuccess) return 0;
        NSData *data = CFBridgingRelease(result);
        if (![data isKindOfClass:NSData.class] || data.length != 48 || !validID(data.bytes)) return 0;
        memcpy(record, data.bytes, 48);
        return 1;
    }
}
int vyn_link_vault_save(const uint8_t *peer, const uint8_t *record) {
    @autoreleasepool {
        if (!validID(peer) || !validID(record)) return 0;
        NSDictionary *q = query(peer);
        NSDictionary *updates = @{ (__bridge id)kSecValueData: [NSData dataWithBytes:record length:48],
                                    (__bridge id)kSecAttrAccessible: (__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly };
        OSStatus status = SecItemUpdate((__bridge CFDictionaryRef)q, (__bridge CFDictionaryRef)updates);
        if (status == errSecItemNotFound) {
            NSMutableDictionary *item = [q mutableCopy];
            [item addEntriesFromDictionary:updates];
            status = SecItemAdd((__bridge CFDictionaryRef)item, NULL);
        }
        return status == errSecSuccess;
    }
}
int vyn_link_vault_remove(const uint8_t *peer) {
    @autoreleasepool {
        if (!validID(peer)) return 0;
        OSStatus status = SecItemDelete((__bridge CFDictionaryRef)query(peer));
        return status == errSecSuccess || status == errSecItemNotFound;
    }
}
