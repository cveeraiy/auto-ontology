// SPDX-FileCopyrightText: Copyright (c) 2024-2026, NVIDIA CORPORATION & AFFILIATES.
// All rights reserved.
// SPDX-License-Identifier: Apache-2.0

import { NextResponse } from 'next/server';
import { getPrisma } from '@/lib/prisma';
import { withPublic } from '@/auth/with-auth';
import { avaSsoConfig } from '@/auth/ava-sso';

/**
 * Public list of registered SSO providers, carrying no secrets.
 *
 * The login page reads it to decide whether to show the "Sign in with SSO"
 * option, so it has to answer before anyone is authenticated.
 */
export const GET = withPublic(async () => {
	const rows = await getPrisma().ssoProvider.findMany({
		select: { providerId: true, issuer: true, domain: true },
	});
	// `providerId` is Better Auth's column name; the API publishes snake_case.
	const providers = rows.map(({ providerId, issuer, domain }) => ({
		provider_id: providerId,
		issuer,
		domain,
		managed: false,
	}));
	const avaSso = avaSsoConfig();
	if (avaSso) {
		providers.unshift({
			provider_id: avaSso.providerId,
			issuer: avaSso.issuer,
			domain: '',
			managed: true,
		});
	}
	return NextResponse.json({ providers });
});
