//
//  OCClientCertificate.h
//  OpenCloudSDK
//
//  Copyright © 2026 OpenCloud GmbH. All rights reserved.
//

/*
 * Copyright (C) 2026, OpenCloud GmbH.
 *
 * This code is covered by the GNU Public License Version 3.
 *
 * For distribution utilizing Apple mechanisms please see https://opencloud.eu/contribute/iOS-license-exception/
 * You should have received a copy of this license along with this program. If not, see <http://www.gnu.org/licenses/gpl-3.0.en.html>.
 *
 */

#import <Foundation/Foundation.h>
#import "OCCertificate.h"

NS_ASSUME_NONNULL_BEGIN

typedef NSString* OCClientCertificateID;

typedef NS_ENUM(NSInteger, OCClientCertificateStatus)
{
	OCClientCertificateStatusNotRequested,	//!< The server did not ask for a client certificate (or an existing connection was reused)
	OCClientCertificateStatusMissing,	//!< The server asked for a client certificate, but the account has none
	OCClientCertificateStatusProvided	//!< The server asked for a client certificate and the account's client certificate was provided
};

/// A client certificate and its private key, used to authenticate to servers (or reverse proxies) that require mutual TLS (mTLS). Immutable.
@interface OCClientCertificate : NSObject <NSSecureCoding>

@property(strong,readonly) OCClientCertificateID identifier; //!< Unique ID, generated on import
@property(strong,readonly) OCCertificate *certificate; //!< The certificate (without private key), f.ex. for display
@property(strong,readonly) NSURLCredential *credential; //!< Credential to respond to NSURLAuthenticationMethodClientCertificate challenges with

- (nullable instancetype)initWithPKCS12Data:(NSData *)pkcs12Data passphrase:(NSString *)passphrase error:(NSError * _Nullable * _Nullable)outError; //!< Returns nil and OCErrorClientCertificatePassphraseIncorrect or OCErrorClientCertificateInvalid if the data can't be used.

+ (BOOL)protectionSpace:(NSURLProtectionSpace *)protectionSpace matchesAnyOfURLs:(nullable NSArray<NSURL *> *)urls; //!< YES if host and port of the server asking for a certificate match those of one of the URLs. Client certificates identify the user, so they must only be provided to servers for which this returns YES.

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

@end

/// Stores client certificates in the keychain shared by the app and its extensions. Bookmarks only store the certificate's ID.
///
/// Newly imported certificates are kept in memory until OCBookmarkManager saves a bookmark referencing them, so
/// that cancelling the setup or editing of an account neither leaves a private key behind nor affects the saved account.
@interface OCClientCertificateStore : NSObject

@property(class,strong,readonly,nonatomic) OCClientCertificateStore *sharedStore;

- (void)addClientCertificate:(OCClientCertificate *)clientCertificate; //!< Makes a certificate available in memory. Not saved until -saveClientCertificatesWithIDs: is called with its ID.
- (nullable OCClientCertificate *)clientCertificateForID:(OCClientCertificateID)identifier;

- (nullable NSError *)saveClientCertificatesWithIDs:(NSSet<OCClientCertificateID> *)identifiers; //!< Writes certificates with these IDs to the keychain if they haven't been yet. Returns an error if any of them could not be saved. These are tried again on the next call.
- (void)removeClientCertificatesWithIDs:(NSSet<OCClientCertificateID> *)identifiers; //!< Removes certificates with these IDs from the keychain. They stay available in memory, so that -saveClientCertificatesWithIDs: can save them again if a bookmark was changed back to them.

@end

NS_ASSUME_NONNULL_END
