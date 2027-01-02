// SPDX-FileCopyrightText: Copyright (c) 2024-2026, NVIDIA CORPORATION & AFFILIATES.
// All rights reserved.
// SPDX-License-Identifier: Apache-2.0

'use client';

import Link from 'next/link';
import { Fragment } from 'react';
import { HeaderIcon } from '@/common/HeaderIcon';
import { Text } from '@/common/Text';
import { appPath } from '@/lib/appPath';

/** Icons from the design system's icon library (AO-IL System), by name. */
export type CrumbIconName =
	| 'chat'
	| 'discovery'
	| 'glossary'
	| 'analysis'
	| 'analytics'
	| 'exploration'
	| 'data'
	| 'settings'
	| 'database'
	| 'schema'
	| 'table'
	| 'column'
	| 'tag'
	| 'zone'
	| 'groups'
	| 'rules'
	| 'semantic-input'
	| 'connection'
	| 'users'
	| 'sso'
	| 'theme'
	| 'import-export'
	| 'user'
	| 'attributes'
	| 'code-bracket'
	| 'term'
	| 'key';

export type BreadcrumbItem = {
	label: string;
	href?: string;
	/** Icon shown ahead of the label. */
	icon?: CrumbIconName;
};

type BreadcrumbsProps = {
	items: BreadcrumbItem[];
	/** Keeps the last crumb a link (when it has an `href`), for a trail that points at its end, not the page it is on. */
	linkLast?: boolean;
};

const CRUMB_MAX_WIDTH = 'max-w-none';

const CRUMB_BASE = `flex min-w-0 ${CRUMB_MAX_WIDTH} items-center gap-1 rounded py-1 pl-1 pr-2 text-sm`;

// The icons are the design library's own files, painted through a mask in the
// text color, so an icon takes the crumb's role colors (primary, secondary,
// hover green) like its label does, from one file. Each icon is drawn at its
// own size and centered in a 24px slot.
const MASK_BASE = 'block shrink-0 bg-current [mask-position:center] [mask-repeat:no-repeat]';
const ICON_SIZE_CLASS: Partial<Record<CrumbIconName, string>> = {
	analytics: 'size-4',
	exploration: 'size-[18px]',
	settings: 'size-[18px]',
	database: 'h-[18px] w-[14px]',
	key: 'size-6 [mask-size:100%_100%]',
};

const CrumbIcon = ({ icon }: { icon: CrumbIconName | undefined }) => {
	if (!icon) return null;
	const file = icon === 'user' ? 'user-role' : icon;
	return (
		<span aria-hidden className="flex size-6 shrink-0 items-center justify-center">
			<span
				className={`${MASK_BASE} ${ICON_SIZE_CLASS[icon] ?? 'size-6'}`}
				style={{ maskImage: `url(${appPath(`/icons/${file}.svg`)})` }}
			/>
		</span>
	);
};

// Three roles, as the design names them:
// - primary: a crumb you can click, so it reads as the stronger text;
// - secondary: the page you are on, quieter because there is nowhere to go;
// - hover: a clickable crumb under the pointer, in the brand green. Its colors
//   and its icon change together, with no fade, so the icon never leads.
const CRUMB_PRIMARY = 'text-body';
const CRUMB_SECONDARY = 'text-secondary';
const CRUMB_HOVER =
	'hover:rounded-lg hover:bg-action-light-hover hover:text-action-text dark:hover:bg-action-light-hover';

export const Breadcrumbs = ({ items, linkLast = false }: BreadcrumbsProps) => {
	return (
		<nav aria-label="Breadcrumb" className="flex min-w-0 items-center gap-0.5 pl-1 pr-5">
			{items.map((item, i) => {
				const isLast = i === items.length - 1;
				const isCurrent = isLast && !linkLast;
				const label = <Text text={item.label} />;

				return (
					<Fragment key={i}>
						{i > 0 && <HeaderIcon name="arrows" />}
						{isCurrent || !item.href ? (
							<span
								aria-current={isCurrent ? 'page' : undefined}
								className={`${CRUMB_BASE} ${isCurrent ? CRUMB_SECONDARY : CRUMB_PRIMARY}`}
							>
								<CrumbIcon icon={item.icon} />
								{label}
							</span>
						) : (
							<Link
								href={item.href}
								className={`group ${CRUMB_BASE} ${CRUMB_PRIMARY} ${CRUMB_HOVER}`}
							>
								<CrumbIcon icon={item.icon} />
								{label}
							</Link>
						)}
					</Fragment>
				);
			})}
		</nav>
	);
};
