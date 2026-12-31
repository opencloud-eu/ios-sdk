//
//  OCClientCertificate.m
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

#import <Security/Security.h>

#import "OCClientCertificate.h"
#import "OCAppIdentity.h"
#import "OCKeychain.h"
#import "OCLogger.h"
#import "NSError+OCError.h"

static NSString *OCClientCertificateKeychainPath = @"clientCertificate";

@implementation OCClientCertificate
{
	NSData *_pkcs12Data;
	NSString *_passphrase;
}

#pragma mark - Init
- (instancetype)initWithPKCS12Data:(NSData *)pkcs12Data passphrase:(NSString *)passphrase error:(NSError **)outError
{
	return ([self initWithIdentifier:NSUUID.UUID.UUIDString PKCS12Data:pkcs12Data passphrase:passphrase error:outError]);
}

- (instancetype)initWithIdentifier:(OCClientCertificateID)identifier PKCS12Data:(NSData *)pkcs12Data passphrase:(NSString *)passphrase error:(NSError **)outError
{
	if ((self = [super init]) != nil)
	{
		NSError *error = nil;

		_identifier = [identifier copy];
		_pkcs12Data = [pkcs12Data copy];
		_passphrase = [passphrase copy];

		if ((error = [self _unpack]) != nil)
		{
			if (outError != NULL) { *outError = error; }
			return (nil);
		}
	}

	return (self);
}

- (nullable NSError *)_unpack
{
	CFArrayRef importedItems = NULL;
	OSStatus status = SecPKCS12Import((__bridge CFDataRef)_pkcs12Data, (__bridge CFDictionaryRef)@{ (__bridge id)kSecImportExportPassphrase : _passphrase }, &importedItems);
	NSArray<NSDictionary<NSString *, id> *> *items = CFBridgingRelease(importedItems);

	if ((status == errSecAuthFailed) || (status == errSecPkcs12VerifyFailure) || (status == errSecPassphraseRequired))
	{
		return (OCError(OCErrorClientCertificatePassphraseIncorrect));
	}

	if (status != errSecSuccess)
	{
		OCLogError(@"Import of PKCS#12 data failed with status=%d", (int)status);
		return (OCError(OCErrorClientCertificateInvalid));
	}

	for (NSDictionary<NSString *, id> *item in items)
	{
		id identityObject = item[(__bridge id)kSecImportItemIdentity];
		SecCertificateRef certificateRef = NULL;

		if (identityObject == nil) { continue; }

		SecIdentityRef identity = (__bridge SecIdentityRef)identityObject;

		if ((SecIdentityCopyCertificate(identity, &certificateRef) == errSecSuccess) && (certificateRef != NULL))
		{
			// The chain starts with the identity's own certificate, which must not be part of the credential's certificates
			NSArray *chain = item[(__bridge id)kSecImportItemCertChain];
			NSArray *intermediates = (chain.count > 1) ? [chain subarrayWithRange:NSMakeRange(1, chain.count-1)] : nil;

			_certificate = [OCCertificate certificateWithCertificateRef:certificateRef hostName:nil];
			_credential = [NSURLCredential credentialWithIdentity:identity certificates:intermediates persistence:NSURLCredentialPersistenceForSession];

			CFRelease(certificateRef);

			return (nil);
		}
	}

	// File contains no private key with matching certificate
	return (OCError(OCErrorClientCertificateInvalid));
}

#pragma mark - Matching
+ (BOOL)protectionSpace:(NSURLProtectionSpace *)protectionSpace matchesAnyOfURLs:(NSArray<NSURL *> *)urls
{
	if (protectionSpace.isProxy) { return (NO); }

	for (NSURL *url in urls)
	{
		// Certificates are only ever requested via TLS, so http:// URLs without port also match the default HTTPS port
		NSInteger port = (url.port != nil) ? url.port.integerValue : 443;

		if ((url.host != nil) && ([url.host caseInsensitiveCompare:protectionSpace.host] == NSOrderedSame) && (port == protectionSpace.port))
		{
			return (YES);
		}
	}

	return (NO);
}

#pragma mark - Secure Coding
+ (BOOL)supportsSecureCoding
{
	return (YES);
}

- (instancetype)initWithCoder:(NSCoder *)decoder
{
	NSString *identifier = [decoder decodeObjectOfClass:NSString.class forKey:@"identifier"];
	NSData *pkcs12Data = [decoder decodeObjectOfClass:NSData.class forKey:@"pkcs12Data"];
	NSString *passphrase = [decoder decodeObjectOfClass:NSString.class forKey:@"passphrase"];

	if ((identifier == nil) || (pkcs12Data == nil) || (passphrase == nil))
	{
		return (nil);
	}

	return ([self initWithIdentifier:identifier PKCS12Data:pkcs12Data passphrase:passphrase error:NULL]);
}

- (void)encodeWithCoder:(NSCoder *)coder
{
	[coder encodeObject:_identifier forKey:@"identifier"];
	[coder encodeObject:_pkcs12Data forKey:@"pkcs12Data"];
	[coder encodeObject:_passphrase forKey:@"passphrase"];
}

#pragma mark - Description
- (NSString *)description
{
	// Must never include PKCS#12 data or passphrase
	return ([NSString stringWithFormat:@"<%@: %p, identifier: %@, commonName: %@>", NSStringFromClass(self.class), self, _identifier, OCLogPrivate(_certificate.commonName)]);
}

@end

@implementation OCClientCertificateStore
{
	NSMutableDictionary<OCClientCertificateID, OCClientCertificate *> *_clientCertificatesByID;
	NSMutableSet<OCClientCertificateID> *_unsavedIDs;
}

+ (OCClientCertificateStore *)sharedStore
{
	static dispatch_once_t onceToken;
	static OCClientCertificateStore *sharedStore;

	dispatch_once(&onceToken, ^{
		sharedStore = [OCClientCertificateStore new];
	});

	return (sharedStore);
}

- (instancetype)init
{
	if ((self = [super init]) != nil)
	{
		_clientCertificatesByID = [NSMutableDictionary new];
		_unsavedIDs = [NSMutableSet new];
	}

	return (self);
}

- (OCKeychain *)_keychain
{
	return (OCAppIdentity.sharedAppIdentity.keychain);
}

- (void)addClientCertificate:(OCClientCertificate *)clientCertificate
{
	@synchronized(self)
	{
		if (_clientCertificatesByID[clientCertificate.identifier] == nil)
		{
			_clientCertificatesByID[clientCertificate.identifier] = clientCertificate;
			[_unsavedIDs addObject:clientCertificate.identifier];
		}
	}
}

- (OCClientCertificate *)clientCertificateForID:(OCClientCertificateID)identifier
{
	@synchronized(self)
	{
		OCClientCertificate *clientCertificate;

		if ((clientCertificate = _clientCertificatesByID[identifier]) == nil)
		{
			NSError *error = nil;

			clientCertificate = [self._keychain readObjectFromKeychainItemForAccount:identifier path:OCClientCertificateKeychainPath allowedClasses:[NSSet setWithObject:OCClientCertificate.class] rootClass:OCClientCertificate.class error:&error];

			if (clientCertificate != nil)
			{
				// Certificates are immutable and IDs never reused, so there's no need to ever refresh this
				_clientCertificatesByID[identifier] = clientCertificate;
			}
			else
			{
				OCLogError(@"Client certificate %@ could not be read from keychain, error=%@", identifier, error);
			}
		}

		return (clientCertificate);
	}
}

- (NSError *)saveClientCertificatesWithIDs:(NSSet<OCClientCertificateID> *)identifiers
{
	NSError *saveError = nil;

	@synchronized(self)
	{
		for (OCClientCertificateID identifier in identifiers)
		{
			if (![_unsavedIDs containsObject:identifier]) { continue; }

			NSError *error = nil;
			NSData *data;

			if ((data = [NSKeyedArchiver archivedDataWithRootObject:_clientCertificatesByID[identifier] requiringSecureCoding:YES error:&error]) != nil)
			{
				error = [self._keychain writeData:data toKeychainItemForAccount:identifier path:OCClientCertificateKeychainPath];
			}

			if ((data != nil) && (error == nil))
			{
				[_unsavedIDs removeObject:identifier];
			}
			else
			{
				OCLogError(@"Client certificate %@ could not be saved to keychain, error=%@", identifier, error);
				saveError = (error != nil) ? error : OCError(OCErrorInternal);
			}
		}
	}

	return (saveError);
}

- (void)removeClientCertificatesWithIDs:(NSSet<OCClientCertificateID> *)identifiers
{
	@synchronized(self)
	{
		for (OCClientCertificateID identifier in identifiers)
		{
			// Bookmarks can be changed back to a certificate at any time, so keep it in memory and save it again if needed
			if ([self clientCertificateForID:identifier] != nil)
			{
				[_unsavedIDs addObject:identifier];
			}

			[self._keychain removeKeychainItemForAccount:identifier path:OCClientCertificateKeychainPath];
		}
	}
}

@end
