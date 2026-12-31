//
//  OCAuthenticationBrowserSessionWebView.m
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

#import <WebKit/WebKit.h>

#import "OCAuthenticationBrowserSessionWebView.h"
#import "OCClientCertificate.h"
#import "OCCertificate.h"
#import "OCLogger.h"
#import "OCMacros.h"
#import "NSError+OCError.h"

@interface OCAuthenticationBrowserSessionWebView () <WKNavigationDelegate, WKUIDelegate>
{
	UINavigationController *_navigationController;
	UIViewController *_viewController;
	WKWebView *_webView;

	NSString *_rejectedHost; // Host whose server certificate was rejected
}
@end

@implementation OCAuthenticationBrowserSessionWebView

- (BOOL)start
{
	UIViewController *hostViewController;

	if ((hostViewController = self.hostViewController) == nil)
	{
		return (NO);
	}

	while ((hostViewController.presentedViewController != nil) && !hostViewController.presentedViewController.isBeingDismissed)
	{
		hostViewController = hostViewController.presentedViewController;
	}

	// Private session: shares no cookies with Safari or previous logins
	WKWebViewConfiguration *configuration = [WKWebViewConfiguration new];
	configuration.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;

	_webView = [[WKWebView alloc] initWithFrame:CGRectZero configuration:configuration];
	_webView.navigationDelegate = self;
	_webView.UIDelegate = self;
	_webView.allowsBackForwardNavigationGestures = YES;

	_viewController = [UIViewController new];
	_viewController.view = _webView;
	_viewController.navigationItem.title = self.url.host;
	_viewController.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel:)];

	_navigationController = [[UINavigationController alloc] initWithRootViewController:_viewController];
	_navigationController.modalInPresentation = YES; // Require an explicit "Cancel", so that the session always completes

	[_webView loadRequest:[NSURLRequest requestWithURL:self.url]];

	[hostViewController presentViewController:_navigationController animated:YES completion:nil];

	dispatch_async(dispatch_get_main_queue(), ^{
		if ((self->_navigationController != nil) && (self->_navigationController.presentingViewController == nil))
		{
			// Presentation refused by UIKit, f.ex. because another view controller is just being dismissed
			OCLogError(@"Login web view could not be presented on %@", hostViewController);
			[self _finishWithCallbackURL:nil error:OCError(OCErrorAuthorizationFailed)];
		}
	});

	return (YES);
}

- (void)cancel:(id)sender
{
	[self _finishWithCallbackURL:nil error:OCError(OCErrorAuthorizationCancelled)];
}

- (void)_finishWithCallbackURL:(NSURL *)callbackURL error:(NSError *)error
{
	UINavigationController *navigationController;

	if ((navigationController = _navigationController) == nil)
	{
		// Already finished
		return;
	}

	_navigationController = nil;
	_webView.navigationDelegate = nil;
	_webView.UIDelegate = nil;
	[_webView stopLoading];

	if (navigationController.presentingViewController == nil)
	{
		// Nothing to dismiss
		[self completedWithCallbackURL:callbackURL error:error];
		return;
	}

	// Complete only after dismissal, so that the completion handler can present other view controllers
	[navigationController.presentingViewController dismissViewControllerAnimated:YES completion:^{
		[self completedWithCallbackURL:callbackURL error:error];
	}];
}

#pragma mark - Navigation
- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler
{
	NSURL *url = navigationAction.request.URL;

	if ((url.scheme != nil) && ([url.scheme caseInsensitiveCompare:self.scheme] == NSOrderedSame))
	{
		decisionHandler(WKNavigationActionPolicyCancel);
		[self _finishWithCallbackURL:url error:nil];
		return;
	}

	if ((url.scheme != nil) && ![@[ @"https", @"http", @"about", @"data", @"blob" ] containsObject:url.scheme.lowercaseString])
	{
		// Links to other apps (f.ex. mailto:) can't be loaded by the web view, which would end the login with an error
		decisionHandler(WKNavigationActionPolicyCancel);

		if (navigationAction.navigationType == WKNavigationTypeLinkActivated)
		{
			[webView.window.windowScene openURL:url options:nil completionHandler:nil];
		}
		return;
	}

	decisionHandler(WKNavigationActionPolicyAllow);
}

- (void)webView:(WKWebView *)webView didCommitNavigation:(WKNavigation *)navigation
{
	// Always show which server is asking for credentials
	_viewController.navigationItem.title = webView.URL.host;
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error
{
	[self _handleNavigationError:error];
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error
{
	// Page started to load, but could not be loaded completely
	[self _handleNavigationError:error];
}

- (void)_handleNavigationError:(NSError *)error
{
	if (![error.domain isEqual:NSURLErrorDomain])
	{
		// F.ex. navigations turned into something else (WebKitErrorFrameLoadInterruptedByPolicyChange)
		OCLogDebug(@"Ignoring navigation error %@", error);
		return;
	}

	if (error.code == NSURLErrorCancelled)
	{
		NSURL *failingURL = OCTypedCast(error.userInfo[NSURLErrorFailingURLErrorKey], NSURL);

		if ((_rejectedHost == nil) || ![_rejectedHost isEqual:failingURL.host])
		{
			// F.ex. navigation superseded by another navigation
			return;
		}

		error = OCError(OCErrorRequestServerCertificateRejected);
	}
	else if (error.code == NSURLErrorClientCertificateRequired)
	{
		error = OCError(OCErrorClientCertificateRequired);
	}
	else if (error.code == NSURLErrorClientCertificateRejected)
	{
		error = OCError(OCErrorClientCertificateRejected);
	}

	[self _finishWithCallbackURL:nil error:error];
}

- (WKWebView *)webView:(WKWebView *)webView createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration forNavigationAction:(WKNavigationAction *)navigationAction windowFeatures:(WKWindowFeatures *)windowFeatures
{
	// Open links targeting new windows in the same web view
	if (navigationAction.targetFrame == nil)
	{
		[webView loadRequest:navigationAction.request];
	}

	return (nil);
}

#pragma mark - Authentication challenges
- (void)webView:(WKWebView *)webView didReceiveAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential * _Nullable))completionHandler
{
	NSURLProtectionSpace *protectionSpace = challenge.protectionSpace;

	if ([protectionSpace.authenticationMethod isEqual:NSURLAuthenticationMethodClientCertificate])
	{
		OCClientCertificate *clientCertificate = OCTypedCast(self.options[OCAuthenticationMethodClientCertificateKey], OCClientCertificate);

		// The login page can redirect to or load content from anywhere, so provide the certificate only to the servers it's meant for
		if ((clientCertificate != nil) && [OCClientCertificate protectionSpace:protectionSpace matchesAnyOfURLs:OCTypedCast(self.options[OCAuthenticationMethodClientCertificateURLsKey], NSArray)])
		{
			completionHandler(NSURLSessionAuthChallengeUseCredential, clientCertificate.credential);
		}
		else
		{
			completionHandler(NSURLSessionAuthChallengePerformDefaultHandling, nil);
		}

		return;
	}

	SecTrustRef serverTrust = protectionSpace.serverTrust;

	if ([protectionSpace.authenticationMethod isEqual:NSURLAuthenticationMethodServerTrust] && (serverTrust != NULL))
	{
		// Accept certificates that are valid or were previously accepted by the user. Unlike for requests by the app, the certificates
		// stored in the bookmark are not considered - which is also the case when logging in through ASWebAuthenticationSession.
		NSString *host = protectionSpace.host;
		NSURLCredential *trustCredential = [NSURLCredential credentialForTrust:serverTrust];

		[[OCCertificate certificateWithTrustRef:serverTrust hostName:host] evaluateWithCompletionHandler:^(OCCertificate *certificate, OCCertificateValidationResult validationResult, NSError *error) {
			dispatch_async(dispatch_get_main_queue(), ^{
				switch (validationResult)
				{
					case OCCertificateValidationResultPassed:
						completionHandler(NSURLSessionAuthChallengePerformDefaultHandling, nil);
					break;

					case OCCertificateValidationResultUserAccepted:
						completionHandler(NSURLSessionAuthChallengeUseCredential, trustCredential);
					break;

					default:
						OCLogError(@"Rejecting server certificate of %@ with validationResult=%lu, error=%@", OCLogPrivate(host), (unsigned long)validationResult, error);
						self->_rejectedHost = host;
						completionHandler(NSURLSessionAuthChallengeCancelAuthenticationChallenge, nil);
					break;
				}
			});
		}];

		return;
	}

	completionHandler(NSURLSessionAuthChallengePerformDefaultHandling, nil);
}

@end
