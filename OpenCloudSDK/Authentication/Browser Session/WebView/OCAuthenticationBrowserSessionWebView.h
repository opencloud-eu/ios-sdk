//
//  OCAuthenticationBrowserSessionWebView.h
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

#import "OCAuthenticationBrowserSession.h"

NS_ASSUME_NONNULL_BEGIN

/// Browser session using an in-app web view. Used for accounts with a client certificate, because
/// ASWebAuthenticationSession can only use client certificates installed on the device via configuration profile.
/// The client certificate is passed as value for OCAuthenticationMethodClientCertificateKey in the options.
@interface OCAuthenticationBrowserSessionWebView : OCAuthenticationBrowserSession

@end

NS_ASSUME_NONNULL_END
