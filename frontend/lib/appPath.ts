// SPDX-FileCopyrightText: Copyright (c) 2026, NVIDIA CORPORATION & AFFILIATES.
// All rights reserved.
// SPDX-License-Identifier: Apache-2.0

export const appBasePath = process.env.NEXT_PUBLIC_APP_BASE_PATH ?? '';
export const appCookiePrefix = appBasePath ? 'auto-ontology' : undefined;

/** Add the deployment prefix to an app-relative path. */
export const appPath = (path: string): string =>
	path.startsWith('/') && !path.startsWith('//') ? `${appBasePath}${path}` : path;

/** Extract the internal pathname from an incoming public request. */
export const internalPath = (pathname: string): string => {
	if (appBasePath && pathname === appBasePath) return '/';
	return appBasePath && pathname.startsWith(`${appBasePath}/`)
		? pathname.slice(appBasePath.length)
		: pathname;
};
