// SPDX-FileCopyrightText: Copyright (c) 2026, NVIDIA CORPORATION & AFFILIATES.
// All rights reserved.
// SPDX-License-Identifier: Apache-2.0

import type { GenericOAuthConfig } from 'better-auth/plugins/generic-oauth';
import { decodeJwt } from 'jose';

export const AVA_SSO_PROVIDER_ID = 'ava';

export const avaSsoConfig = (): (GenericOAuthConfig & { issuer: string }) | undefined => {
	const { AVA_SSO_ISSUER, AVA_SSO_CLIENT_ID, AVA_SSO_CLIENT_SECRET } = process.env;
	if (!AVA_SSO_ISSUER || !AVA_SSO_CLIENT_ID || !AVA_SSO_CLIENT_SECRET) return;

	const issuer = AVA_SSO_ISSUER.replace(/\/+$/, '');
	return {
		issuer,
		providerId: AVA_SSO_PROVIDER_ID,
		clientId: AVA_SSO_CLIENT_ID,
		clientSecret: AVA_SSO_CLIENT_SECRET,
		discoveryUrl: `${issuer}/.well-known/openid-configuration`,
		requireIdTokenVerification: true,
		pkce: true,
		scopes: ['openid', 'profile', 'email'],
		async getUserInfo({ accessToken, idToken }) {
			if (!accessToken || !idToken) return null;
			// Better Auth verifies the ID token before calling this handler.
			const subject = decodeJwt(idToken).sub;
			const response = await fetch(`${issuer}/protocol/openid-connect/userinfo`, {
				headers: { Authorization: `Bearer ${accessToken}` },
				cache: 'no-store',
				redirect: 'error',
				signal: AbortSignal.timeout(5000),
			});
			if (!response.ok) return null;
			const profile = await response.json();
			const roles: unknown = profile.ontology_roles;
			if (
				typeof profile.sub !== 'string' ||
				profile.sub !== subject ||
				typeof profile.email !== 'string' ||
				!Array.isArray(roles) ||
				!roles.some((role) => role === 'ai_engineer' || role === 'system_admin')
			) {
				return null;
			}
			return {
				sub: profile.sub,
				email: profile.email,
				emailVerified: profile.email_verified === true,
				name: typeof profile.name === 'string' ? profile.name : profile.email,
			};
		},
	};
};
