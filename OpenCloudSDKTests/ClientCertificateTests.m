//
//  ClientCertificateTests.m
//  OpenCloudSDKTests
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
#import <WebKit/WebKit.h>
#import <XCTest/XCTest.h>
#import <OpenCloudSDK/OpenCloudSDK.h>
#import <objc/runtime.h>

// Self-signed test certificate (CN=Test Client) with private key. Passphrase: test
static NSString *TestClientCertificatePKCS12 = @"MIIEBAIBAzCCA7IGCSqGSIb3DQEHAaCCA6MEggOfMIIDmzCCAkoGCSqGSIb3DQEHBqCCAjswggI3AgEAMIICMAYJKoZIhvcNAQcBMF8GCSqGSIb3DQEFDTBSMDEGCSqGSIb3DQEFDDAkBBBSs1WWXKiyH6+YI8LaEzjkAgIIADAMBggqhkiG9w0CCQUAMB0GCWCGSAFlAwQBKgQQlila7aXcelkZooWZAXZLvoCCAcDHYg/O68UwrpJ8DEiKnzm64TGb2BBUKffM/VazyfNwQru28/YwoNmFjfbSP51DEoILCfPY8LO6awQm2nkOkZOWuSrKQ9geI+I6R/yX7oRqs3KljqZajI+jFhDuMWd7WDQqrwiD5tGuw9NliHU5YXonEJsw1OuTZAQ3y5A6YLd7pdPpbXD4iw/1LbBINsuP9jm4Dkynbko8Oipm9/LJ/GPEBIES0Dmg1xVCDjNuIx1pVjtX0EkRvLcB8UVXPyvz1g07AOHqx357AFfa1EGzoFngV1L//R/re33AfYnr4YMISTeA/VzTRRMvqc42KCyiJV29CF2oOcG2bW3CHnn7M9/9XmyjJpvYIObW7NddzS/1jwPPDC+E3BCZXM8gQtXr3fL4pYIpBUvd/Mj9H7bw81Zf68/ZnbOThWmtgKDiaFAmpqS0V3KBEKY+Y+D+hLAx1ushlu7mHLGWZsaUoLka1QmbwQWT7aUMxPow+9Ds2DWxYYpNjBIg64dqEFblxmzkNuf9DHh5vv9SmO94SLAfpkweBpIsbJlfjbvxsqoNiZhAbTd3RRD/0eH3/jrk4xwQUkZqB1Xz+xUbj4z/eNnpD5rzMIIBSQYJKoZIhvcNAQcBoIIBOgSCATYwggEyMIIBLgYLKoZIhvcNAQwKAQKggfcwgfQwXwYJKoZIhvcNAQUNMFIwMQYJKoZIhvcNAQUMMCQEEMAgjJ8CWHqM7EoEMNNKZcECAggAMAwGCCqGSIb3DQIJBQAwHQYJYIZIAWUDBAEqBBAizrNjYlw2Bzv6X7t5VuB5BIGQ30FzJ03fFwrpkmtlvOvOlMZcYLrkRoj8NlEDPgNS2s2NAwtDSVkq+nTChRgZzvsyF/6OBpyMA7oapEqzCHwpo379VCJ+XyCAjDrw+lNq2dZf0Rto8Oe/rTgS4R1gV+QIFRIEkNeEKGz+qObrpswPNNMJvDd0TdpcvcPnbe9L2kHlUXImyyr/SuH+4Q95e/kPMSUwIwYJKoZIhvcNAQkVMRYEFKQahfkjMTGaXmRkXai1e5XIRpoaMEkwMTANBglghkgBZQMEAgEFAAQgIdM1p4Qm9putdYOkUZVOdtrhhtCb1/5E2YTK+8pXVAsEEBZnIvpE/Q9WD0Bb1snpdEwCAggA";

@interface OCHTTPPipeline (ClientCertificateTests)
- (NSError *)_errorForClientCertificateStatus:(OCClientCertificateStatus)clientCertificateStatus error:(NSError *)error;
@end

@interface OCAuthenticationMethodOpenIDConnect (ClientCertificateTests)
- (void)_updateLoginServerURLsForConnection:(OCConnection *)connection;
@end

// Navigation to a URL, triggered by tapping a link
@interface TestNavigationAction : WKNavigationAction
@property(strong) NSURL *testURL;
@end

@implementation TestNavigationAction
- (NSURLRequest *)request { return ([NSURLRequest requestWithURL:self.testURL]); }
- (WKNavigationType)navigationType { return (WKNavigationTypeLinkActivated); }
@end

// Server that asks for a client certificate with the first request - and then answers all requests on that connection with 403
@interface TestForbiddingServer : NSObject <OCConnectionHostSimulator>
@property(assign) BOOL askedForCertificate;
@end

@implementation TestForbiddingServer
- (BOOL)connection:(OCConnection *)connection pipeline:(OCHTTPPipeline *)pipeline simulateRequestHandling:(OCHTTPRequest *)request completionHandler:(void (^)(OCHTTPResponse * _Nonnull))completionHandler
{
	OCHTTPResponse *response = [OCHTTPResponse responseWithRequest:request HTTPError:nil];

	response.httpURLResponse = [[NSHTTPURLResponse alloc] initWithURL:request.url statusCode:403 HTTPVersion:@"HTTP/1.1" headerFields:@{ @"Content-Type" : @"text/html" }];
	response.bodyData = [[@"<html>Forbidden</html>" dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
	response.clientCertificateStatus = self.askedForCertificate ? OCClientCertificateStatusNotRequested : OCClientCertificateStatusMissing;

	self.askedForCertificate = YES;

	dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
		completionHandler(response);
	});

	return (NO);
}
@end

@interface ClientCertificateTests : XCTestCase
@end

@implementation ClientCertificateTests

- (OCClientCertificate *)importTestCertificate
{
	NSError *error = nil;
	OCClientCertificate *clientCertificate = [[OCClientCertificate alloc] initWithPKCS12Data:[[NSData alloc] initWithBase64EncodedString:TestClientCertificatePKCS12 options:0] passphrase:@"test" error:&error];

	XCTAssertNil(error);
	XCTAssertNotNil(clientCertificate);

	return (clientCertificate);
}

- (NSData *)keychainDataForID:(OCClientCertificateID)identifier
{
	return ([OCAppIdentity.sharedAppIdentity.keychain readDataFromKeychainItemForAccount:identifier path:@"clientCertificate"]);
}

- (void)testImport
{
	OCClientCertificate *clientCertificate = [self importTestCertificate];

	XCTAssertEqualObjects(clientCertificate.certificate.commonName, @"Test Client");
	XCTAssert(clientCertificate.credential.identity != NULL);
	XCTAssertFalse([clientCertificate.description containsString:TestClientCertificatePKCS12]);

	// Every import gets its own ID
	XCTAssertNotEqualObjects(clientCertificate.identifier, [self importTestCertificate].identifier);
}

- (void)testImportErrors
{
	NSError *error = nil;

	XCTAssertNil([[OCClientCertificate alloc] initWithPKCS12Data:[[NSData alloc] initWithBase64EncodedString:TestClientCertificatePKCS12 options:0] passphrase:@"wrong" error:&error]);
	XCTAssertTrue([error isOCErrorWithCode:OCErrorClientCertificatePassphraseIncorrect]);

	error = nil;
	XCTAssertNil([[OCClientCertificate alloc] initWithPKCS12Data:[@"no certificate" dataUsingEncoding:NSUTF8StringEncoding] passphrase:@"test" error:&error]);
	XCTAssertTrue([error isOCErrorWithCode:OCErrorClientCertificateInvalid]);
}

- (void)testArchiving
{
	NSError *error = nil;
	OCClientCertificate *clientCertificate = [self importTestCertificate];
	NSData *data = [NSKeyedArchiver archivedDataWithRootObject:clientCertificate requiringSecureCoding:YES error:&error];
	OCClientCertificate *restoredCertificate = [NSKeyedUnarchiver unarchivedObjectOfClass:OCClientCertificate.class fromData:data error:&error];

	XCTAssertNil(error);
	XCTAssertEqualObjects(restoredCertificate.identifier, clientCertificate.identifier);
	XCTAssertEqualObjects(restoredCertificate.certificate.certificateData, clientCertificate.certificate.certificateData);
	XCTAssert(restoredCertificate.credential.identity != NULL);
}

- (void)testEditingCopyDoesNotAffectOriginal
{
	OCBookmark *bookmark = [OCBookmark bookmarkForURL:[NSURL URLWithString:@"https://localhost/"]];
	OCClientCertificate *clientCertificate = [self importTestCertificate];

	bookmark.clientCertificate = clientCertificate;

	OCBookmark *editedBookmark = [bookmark copy];
	XCTAssertEqualObjects(editedBookmark.clientCertificate.identifier, clientCertificate.identifier);

	editedBookmark.clientCertificate = nil;

	XCTAssertNil(editedBookmark.clientCertificate);
	XCTAssertEqualObjects(bookmark.clientCertificate.identifier, clientCertificate.identifier);
}

- (void)testAdoptConnectionSettings
{
	OCBookmark *bookmark = [OCBookmark bookmarkForURL:[NSURL URLWithString:@"https://localhost/"]];
	OCBookmark *temporaryBookmark = [OCBookmark bookmarkForURL:bookmark.url];

	bookmark.clientCertificate = [self importTestCertificate];
	bookmark.userInfo[OCBookmarkUserInfoKeyCustomHTTPHeaderName] = @"X-Test";
	bookmark.userInfo[OCBookmarkUserInfoKeyCustomHTTPHeaderValue] = @"1";

	[temporaryBookmark adoptConnectionSettingsFrom:bookmark];

	XCTAssertEqualObjects(temporaryBookmark.clientCertificate.identifier, bookmark.clientCertificate.identifier);
	XCTAssertEqualObjects(temporaryBookmark.userInfo[OCBookmarkUserInfoKeyCustomHTTPHeaderName], @"X-Test");
	XCTAssertEqualObjects(temporaryBookmark.userInfo[OCBookmarkUserInfoKeyCustomHTTPHeaderValue], @"1");
	XCTAssertNil(temporaryBookmark.userInfo[OCBookmarkUserInfoKeyCustomHTTPHeaderName2]);
}

- (void)testKeychainLifecycle
{
	OCBookmarkManager *manager = OCBookmarkManager.sharedBookmarkManager;
	OCBookmark *bookmark = [OCBookmark bookmarkForURL:[NSURL URLWithString:@"https://localhost/"]];
	OCClientCertificate *firstCertificate = [self importTestCertificate], *secondCertificate = [self importTestCertificate];

	// Not saved before the bookmark is
	bookmark.clientCertificate = firstCertificate;
	XCTAssertNil([self keychainDataForID:firstCertificate.identifier]);

	[manager addBookmark:bookmark];
	XCTAssertNotNil([self keychainDataForID:firstCertificate.identifier]);

	// A new store (=> as in other processes) can load it from the keychain
	XCTAssertEqualObjects([[OCClientCertificateStore new] clientCertificateForID:firstCertificate.identifier].certificate.commonName, @"Test Client");

	// Replacing the certificate removes the previous one
	OCBookmark *editedBookmark = [bookmark copy];
	editedBookmark.clientCertificate = secondCertificate;
	XCTAssertNil([self keychainDataForID:secondCertificate.identifier]);

	[bookmark setValuesFrom:editedBookmark];
	[manager updateBookmark:bookmark];
	XCTAssertNil([self keychainDataForID:firstCertificate.identifier]);
	XCTAssertNotNil([self keychainDataForID:secondCertificate.identifier]);

	// Removing the account removes the certificate
	[manager removeBookmark:bookmark];
	XCTAssertNil([self keychainDataForID:secondCertificate.identifier]);
}

- (void)saveBookmark:(OCBookmark *)bookmark changingClientCertificateWhileSavingTo:(OCClientCertificate *)clientCertificate
{
	// Change the bookmark when the certificate is written to the keychain, as another thread could
	Method writeMethod = class_getInstanceMethod(OCKeychain.class, @selector(writeData:toKeychainItemForAccount:path:));
	__block NSError *(*originalImplementation)(id, SEL, NSData *, NSString *, NSString *) = NULL;
	__block BOOL changed = NO;

	IMP changingImplementation = imp_implementationWithBlock(^NSError *(OCKeychain *keychain, NSData *data, NSString *account, NSString *path) {
		if (!changed)
		{
			changed = YES;
			bookmark.clientCertificate = clientCertificate;
		}

		return (originalImplementation(keychain, @selector(writeData:toKeychainItemForAccount:path:), data, account, path));
	});

	originalImplementation = (void *)method_setImplementation(writeMethod, changingImplementation);

	[OCBookmarkManager.sharedBookmarkManager updateBookmark:bookmark];

	method_setImplementation(writeMethod, (IMP)originalImplementation);
	imp_removeBlock(changingImplementation);

	XCTAssertTrue(changed);
}

- (OCClientCertificateID)savedClientCertificateIDForBookmark:(OCBookmark *)bookmark
{
	NSData *savedBookmarks = [NSData dataWithContentsOfURL:OCBookmarkManager.sharedBookmarkManager.bookmarkStoreURL];

	for (OCBookmark *savedBookmark in [NSKeyedUnarchiver unarchiveObjectWithData:savedBookmarks])
	{
		if ([savedBookmark.uuid isEqual:bookmark.uuid])
		{
			return ((OCClientCertificateID)savedBookmark.userInfo[OCBookmarkUserInfoKeyClientCertificateID]);
		}
	}

	return (nil);
}

- (void)testSavedBookmarkCertificateIsInKeychainIfReplacedWhileSaving
{
	OCBookmarkManager *manager = OCBookmarkManager.sharedBookmarkManager;
	OCBookmark *bookmark = [OCBookmark bookmarkForURL:[NSURL URLWithString:@"https://localhost/"]];
	OCClientCertificate *firstCertificate = [self importTestCertificate], *secondCertificate = [self importTestCertificate];

	[manager addBookmark:bookmark];

	bookmark.clientCertificate = firstCertificate;
	[self saveBookmark:bookmark changingClientCertificateWhileSavingTo:secondCertificate];

	OCClientCertificateID savedID = [self savedClientCertificateIDForBookmark:bookmark];
	XCTAssertNotNil(savedID);
	XCTAssertNotNil([self keychainDataForID:savedID]);

	// The next save includes the change
	[manager updateBookmark:bookmark];
	XCTAssertEqualObjects([self savedClientCertificateIDForBookmark:bookmark], secondCertificate.identifier);
	XCTAssertNotNil([self keychainDataForID:secondCertificate.identifier]);
	XCTAssertNil([self keychainDataForID:firstCertificate.identifier]);

	[manager removeBookmark:bookmark];
	XCTAssertNil([self keychainDataForID:secondCertificate.identifier]);
}

- (void)testSavedBookmarkCertificateIsInKeychainIfRevertedWhileSaving
{
	OCBookmarkManager *manager = OCBookmarkManager.sharedBookmarkManager;
	OCBookmark *bookmark = [OCBookmark bookmarkForURL:[NSURL URLWithString:@"https://localhost/"]];
	OCClientCertificate *firstCertificate = [self importTestCertificate], *secondCertificate = [self importTestCertificate];

	bookmark.clientCertificate = firstCertificate;
	[manager addBookmark:bookmark];

	bookmark.clientCertificate = secondCertificate;
	[self saveBookmark:bookmark changingClientCertificateWhileSavingTo:firstCertificate];

	OCClientCertificateID savedID = [self savedClientCertificateIDForBookmark:bookmark];
	XCTAssertNotNil(savedID);
	XCTAssertNotNil([self keychainDataForID:savedID]);

	// The certificate now used by the bookmark must not be missing after the next save
	[manager updateBookmark:bookmark];
	XCTAssertEqualObjects([self savedClientCertificateIDForBookmark:bookmark], firstCertificate.identifier);
	XCTAssertNotNil([self keychainDataForID:firstCertificate.identifier]);
	XCTAssertNil([self keychainDataForID:secondCertificate.identifier]);

	[manager removeBookmark:bookmark];
	XCTAssertNil([self keychainDataForID:firstCertificate.identifier]);
}

- (void)testCertificateIsSavedAgainIfRestoredBeforeRemoval
{
	OCBookmarkManager *manager = OCBookmarkManager.sharedBookmarkManager;
	OCBookmark *bookmark = [OCBookmark bookmarkForURL:[NSURL URLWithString:@"https://localhost/"]];
	OCClientCertificate *firstCertificate = [self importTestCertificate], *secondCertificate = [self importTestCertificate];

	bookmark.clientCertificate = firstCertificate;
	[manager addBookmark:bookmark];

	// Change back to the first certificate right before it's removed, as another thread could
	Method removeMethod = class_getInstanceMethod(OCClientCertificateStore.class, @selector(removeClientCertificatesWithIDs:));
	__block void (*originalImplementation)(id, SEL, NSSet *) = NULL;
	__block BOOL restored = NO;

	IMP restoringImplementation = imp_implementationWithBlock(^(OCClientCertificateStore *store, NSSet<OCClientCertificateID> *identifiers) {
		if ([identifiers containsObject:firstCertificate.identifier])
		{
			restored = YES;
			bookmark.clientCertificate = firstCertificate;
		}

		originalImplementation(store, @selector(removeClientCertificatesWithIDs:), identifiers);
	});

	originalImplementation = (void *)method_setImplementation(removeMethod, restoringImplementation);

	bookmark.clientCertificate = secondCertificate;
	[manager updateBookmark:bookmark];

	method_setImplementation(removeMethod, (IMP)originalImplementation);
	imp_removeBlock(restoringImplementation);

	XCTAssertTrue(restored);
	XCTAssertNotNil([self keychainDataForID:[self savedClientCertificateIDForBookmark:bookmark]]);

	[manager updateBookmark:bookmark];
	XCTAssertEqualObjects([self savedClientCertificateIDForBookmark:bookmark], firstCertificate.identifier);
	XCTAssertNotNil([self keychainDataForID:firstCertificate.identifier]);
	XCTAssertNil([self keychainDataForID:secondCertificate.identifier]);

	[manager removeBookmark:bookmark];
	XCTAssertNil([self keychainDataForID:firstCertificate.identifier]);
}

- (void)testKeychainFailureKeepsSavedCertificate
{
	OCBookmarkManager *manager = OCBookmarkManager.sharedBookmarkManager;
	OCBookmark *bookmark = [OCBookmark bookmarkForURL:[NSURL URLWithString:@"https://localhost/"]];
	OCClientCertificate *firstCertificate = [self importTestCertificate], *secondCertificate = [self importTestCertificate];

	bookmark.clientCertificate = firstCertificate;
	[manager addBookmark:bookmark];

	NSData *savedBookmarks = [NSData dataWithContentsOfURL:manager.bookmarkStoreURL];
	XCTAssertNotNil(savedBookmarks);

	// Let writing to the keychain fail
	Method writeMethod = class_getInstanceMethod(OCKeychain.class, @selector(writeData:toKeychainItemForAccount:path:));
	IMP failingImplementation = imp_implementationWithBlock(^NSError *(OCKeychain *keychain, NSData *data, NSString *account, NSString *path) {
		return ([NSError errorWithDomain:NSOSStatusErrorDomain code:errSecInteractionNotAllowed userInfo:nil]);
	});
	IMP originalImplementation = method_setImplementation(writeMethod, failingImplementation);

	bookmark.clientCertificate = secondCertificate;
	[manager updateBookmark:bookmark];

	method_setImplementation(writeMethod, originalImplementation);
	imp_removeBlock(failingImplementation);

	// Saved bookmark and certificate are unchanged
	XCTAssertEqualObjects([NSData dataWithContentsOfURL:manager.bookmarkStoreURL], savedBookmarks);
	XCTAssertNotNil([self keychainDataForID:firstCertificate.identifier]);
	XCTAssertNil([self keychainDataForID:secondCertificate.identifier]);

	// Saving again succeeds and replaces the previous certificate
	[manager updateBookmark:bookmark];
	XCTAssertNotEqualObjects([NSData dataWithContentsOfURL:manager.bookmarkStoreURL], savedBookmarks);
	XCTAssertNil([self keychainDataForID:firstCertificate.identifier]);
	XCTAssertNotNil([self keychainDataForID:secondCertificate.identifier]);

	[manager removeBookmark:bookmark];
	XCTAssertNil([self keychainDataForID:secondCertificate.identifier]);
}

- (NSURLProtectionSpace *)protectionSpaceForHost:(NSString *)host port:(NSInteger)port
{
	return ([[NSURLProtectionSpace alloc] initWithHost:host port:port protocol:NSURLProtectionSpaceHTTPS realm:nil authenticationMethod:NSURLAuthenticationMethodClientCertificate]);
}

- (void)testCertificateIsOnlyProvidedToAccountServers
{
	OCBookmark *bookmark = [OCBookmark bookmarkForURL:[NSURL URLWithString:@"https://cloud.example.com/"]];

	XCTAssertNil([bookmark clientCertificateForProtectionSpace:[self protectionSpaceForHost:@"cloud.example.com" port:443]]);

	bookmark.clientCertificate = [self importTestCertificate];

	XCTAssertNotNil([bookmark clientCertificateForProtectionSpace:[self protectionSpaceForHost:@"cloud.example.com" port:443]]);
	XCTAssertNotNil([bookmark clientCertificateForProtectionSpace:[self protectionSpaceForHost:@"CLOUD.example.com" port:443]]);
	XCTAssertNil([bookmark clientCertificateForProtectionSpace:[self protectionSpaceForHost:@"cloud.example.com" port:8443]]);
	XCTAssertNil([bookmark clientCertificateForProtectionSpace:[self protectionSpaceForHost:@"example.com" port:443]]);
	XCTAssertNil([bookmark clientCertificateForProtectionSpace:[self protectionSpaceForHost:@"cloud.example.com.evil.com" port:443]]);
	XCTAssertNil([bookmark clientCertificateForProtectionSpace:[self protectionSpaceForHost:@"login.example.com" port:8443]]);

	// Login server on a different host. Must also be known after a restart, f.ex. to refresh tokens
	bookmark.loginServerURLs = @[ [NSURL URLWithString:@"https://login.example.com:8443/"] ];

	NSData *bookmarkData = bookmark.bookmarkData;
	OCBookmark *restoredBookmark = [OCBookmark bookmarkFromBookmarkData:bookmarkData];

	XCTAssertEqualObjects(restoredBookmark.loginServerURLs, bookmark.loginServerURLs);
	XCTAssertNotNil([restoredBookmark clientCertificateForProtectionSpace:[self protectionSpaceForHost:@"login.example.com" port:8443]]);
	XCTAssertNil([restoredBookmark clientCertificateForProtectionSpace:[self protectionSpaceForHost:@"login.example.com" port:443]]);

	// Previous URL of an account whose server has moved
	bookmark.originURL = [NSURL URLWithString:@"https://old.example.com:9200/"];
	XCTAssertNotNil([bookmark clientCertificateForProtectionSpace:[self protectionSpaceForHost:@"old.example.com" port:9200]]);
}

- (void)testLoginServerURLsFromOpenIDConfiguration
{
	OCBookmark *bookmark = [OCBookmark bookmarkForURL:[NSURL URLWithString:@"https://cloud.example.com/"]];
	OCConnection *connection = [[OCConnection alloc] initWithBookmark:bookmark];
	OCAuthenticationMethodOpenIDConnect *authenticationMethod = [OCAuthenticationMethodOpenIDConnect new];

	// Must not forget the login server as long as there's no newer information
	bookmark.loginServerURLs = @[ [NSURL URLWithString:@"https://known.example.com/"] ];
	[authenticationMethod _updateLoginServerURLsForConnection:connection];
	XCTAssertEqualObjects(connection.bookmark.loginServerURLs, (@[ [NSURL URLWithString:@"https://known.example.com/"] ]));

	[authenticationMethod setValue:[NSURL URLWithString:@"https://login.example.com/realms/cloud"] forKey:@"_webFingerIssuerURL"];
	[authenticationMethod setValue:@{
		@"authorization_endpoint" : @"https://login.example.com/realms/cloud/auth",
		@"token_endpoint" : @"https://token.example.com:8443/token",
		@"jwks_uri" : @"https://other.example.com/jwks"
	} forKey:@"_openIDConfig"];
	[authenticationMethod _updateLoginServerURLsForConnection:connection];

	XCTAssertEqualObjects([connection.bookmark.loginServerURLs valueForKey:@"host"], (@[ @"login.example.com", @"token.example.com" ]));
}

- (void)testConnectionLossIsNotReportedAsCertificateError
{
	OCHTTPPipeline *pipeline = [OCHTTPPipeline alloc];
	NSError *connectionLost = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNetworkConnectionLost userInfo:@{ NSURLSessionDownloadTaskResumeData : [NSData data] }];
	NSError *certificateRequired = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorClientCertificateRequired userInfo:nil];

	XCTAssertEqual([pipeline _errorForClientCertificateStatus:OCClientCertificateStatusMissing error:connectionLost], connectionLost);
	XCTAssertEqual([pipeline _errorForClientCertificateStatus:OCClientCertificateStatusProvided error:connectionLost], connectionLost);
	XCTAssertTrue([[pipeline _errorForClientCertificateStatus:OCClientCertificateStatusMissing error:certificateRequired] isOCErrorWithCode:OCErrorClientCertificateRequired]);
}

- (void)testSetupReportsMissingCertificateIfConnectionIsReused
{
	XCTestExpectation *setupExpectation = [self expectationWithDescription:@"Setup finished"];
	OCConnection *connection = [[OCConnection alloc] initWithBookmark:[OCBookmark bookmarkForURL:[NSURL URLWithString:@"https://cloud.example.com/"]]];
	TestForbiddingServer *server = [TestForbiddingServer new];

	connection.hostSimulator = server;

	[connection prepareForSetupWithOptions:nil completionHandler:^(OCIssue *issue, NSURL *suggestedURL, NSArray<OCAuthenticationMethodIdentifier> *supportedMethods, NSArray<OCAuthenticationMethodIdentifier> *preferredAuthenticationMethods, OCAuthenticationMethodBookmarkAuthenticationDataGenerationOptions generationOptions) {
		XCTAssertEqual(issue.issues.count, 1);
		XCTAssertTrue([issue.issues.firstObject.error isOCErrorWithCode:OCErrorClientCertificateRequired], @"%@", issue.issues.firstObject.error);
		[setupExpectation fulfill];
	}];

	[self waitForExpectationsWithTimeout:20 handler:nil];
	XCTAssertTrue(server.askedForCertificate);
}

- (void)testConnectionsAreNotSharedBetweenCertificates
{
	// Servers ask for a certificate once per network connection. Reusing one would keep authenticating with the previous certificate
	OCBookmark *bookmark = [OCBookmark bookmarkForURL:[NSURL URLWithString:@"https://localhost/"]];
	OCConnection *connectionWithoutCertificate = [[OCConnection alloc] initWithBookmark:[bookmark copy]];

	bookmark.clientCertificate = [self importTestCertificate];
	OCConnection *connection = [[OCConnection alloc] initWithBookmark:[bookmark copy]];
	OCConnection *connectionWithSameCertificate = [[OCConnection alloc] initWithBookmark:[bookmark copy]];

	bookmark.clientCertificate = [self importTestCertificate];
	OCConnection *connectionWithOtherCertificate = [[OCConnection alloc] initWithBookmark:[bookmark copy]];

	XCTAssertNotNil(connection.ephermalPipeline);
	XCTAssertEqual(connection.ephermalPipeline, connectionWithSameCertificate.ephermalPipeline);
	XCTAssertNotEqual(connection.ephermalPipeline, connectionWithoutCertificate.ephermalPipeline);
	XCTAssertNotEqual(connection.ephermalPipeline, connectionWithOtherCertificate.ephermalPipeline);
}

#pragma mark - Login web view
- (OCAuthenticationBrowserSession<WKNavigationDelegate> *)webViewSessionWithOptions:(NSDictionary *)options completionHandler:(OCAuthenticationBrowserSessionCompletionHandler)completionHandler
{
	return ([[NSClassFromString(@"OCAuthenticationBrowserSessionWebView") alloc] initWithURL:[NSURL URLWithString:@"https://login.example.invalid/"] callbackURLScheme:@"oc" options:options completionHandler:completionHandler]);
}

- (void)testLoginEndsIfWebViewCannotBePresented
{
	XCTestExpectation *completionExpectation = [self expectationWithDescription:@"Login finished"];
	UIViewController *viewControllerWithoutWindow = [UIViewController new];

	OCAuthenticationBrowserSession *session = [self webViewSessionWithOptions:@{ OCAuthenticationMethodPresentingViewControllerKey : viewControllerWithoutWindow } completionHandler:^(NSURL *callbackURL, NSError *error) {
		XCTAssertNil(callbackURL);
		XCTAssertNotNil(error);
		[completionExpectation fulfill];
	}];

	[session start];

	[self waitForExpectationsWithTimeout:10 handler:nil];
}

- (void)testLoginEndsIfConnectionIsLostWhileLoadingPage
{
	XCTestExpectation *completionExpectation = [self expectationWithDescription:@"Login finished"];
	NSError *connectionLost = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNetworkConnectionLost userInfo:nil];

	OCAuthenticationBrowserSession<WKNavigationDelegate> *session = [self webViewSessionWithOptions:nil completionHandler:^(NSURL *callbackURL, NSError *error) {
		XCTAssertEqualObjects(error, connectionLost);
		[completionExpectation fulfill];
	}];

	[session setValue:[UINavigationController new] forKey:@"_navigationController"]; // Session in progress
	[session webView:[WKWebView new] didFailNavigation:nil withError:connectionLost];

	[self waitForExpectationsWithTimeout:10 handler:nil];
}

- (void)testLoginContinuesAfterTappingLinkToOtherApp
{
	OCAuthenticationBrowserSession<WKNavigationDelegate> *session = [self webViewSessionWithOptions:nil completionHandler:^(NSURL *callbackURL, NSError *error) {
		XCTFail(@"Login must not end");
	}];

	[session setValue:[UINavigationController new] forKey:@"_navigationController"]; // Session in progress

	// The web view can't load these. Trying to do so would end the login with an error
	NSDictionary<NSString *, NSNumber *> *expectedPolicies = @{
		@"mailto:support@example.com" : @(WKNavigationActionPolicyCancel),
		@"tel:+49123" : @(WKNavigationActionPolicyCancel),
		@"https://login.example.com/reset" : @(WKNavigationActionPolicyAllow),
		@"about:blank" : @(WKNavigationActionPolicyAllow)
	};

	[expectedPolicies enumerateKeysAndObjectsUsingBlock:^(NSString *urlString, NSNumber *expectedPolicy, BOOL *stop) {
		TestNavigationAction *navigationAction = [TestNavigationAction new];
		__block NSNumber *policy = nil;

		navigationAction.testURL = [NSURL URLWithString:urlString];

		[session webView:[WKWebView new] decidePolicyForNavigationAction:navigationAction decisionHandler:^(WKNavigationActionPolicy decidedPolicy) {
			policy = @(decidedPolicy);
		}];

		XCTAssertEqualObjects(policy, expectedPolicy, @"%@", urlString);
	}];
}

- (void)testBrowserSessionIsPrivate
{
	XCTAssertEqual([OCAuthenticationMethodOAuth2 browserSessionPrivacyWithOptions:@{ OCAuthenticationMethodClientCertificateKey : [self importTestCertificate] }], OCAuthenticationBrowserSessionPrivacyPrivate);
}

@end
