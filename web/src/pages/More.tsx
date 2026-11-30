import { Link } from "react-router";
import { ChevronRight } from "lucide-react";
import { navItems } from "../components/Layout";
import { PageTitle } from "../components/Form";

/// The phone tab bar's More tab: every page that has no tab of its own.
export function MorePage() {
  return (
    <div>
      <PageTitle>More</PageTitle>
      <ul className="divide-y divide-slate-100 overflow-hidden rounded-xl border border-slate-200 bg-white dark:divide-slate-800 dark:border-slate-800 dark:bg-slate-900">
        {navItems.filter((item) => !item.tab).map(({ to, label, icon: Icon }) => (
          <li key={to}>
            <Link to={to} className="flex min-h-14 items-center gap-3 px-4 text-base font-medium hover:bg-slate-50 dark:hover:bg-slate-800/60">
              <Icon className="size-5 text-slate-500" aria-hidden="true" />
              <span className="flex-1">{label}</span>
              <ChevronRight className="size-4 text-slate-400" aria-hidden="true" />
            </Link>
          </li>
        ))}
      </ul>
    </div>
  );
}
