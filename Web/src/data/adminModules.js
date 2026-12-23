import { BarChart3, CircleUserRound, Coins, Database, Gauge, MessageSquare, ShieldAlert, ShoppingBasket, Sprout, Store, Stethoscope, Users } from "lucide-react";

export const ADMIN_GROUPS = [
  {
    title: "Workspace",
    modules: [
      { path: "/dashboard", title: "Dashboard", icon: Gauge },
      { path: "/userManage", title: "User Management", icon: Users, description: "View, add, and manage AGRHI members." },
      { path: "/account", title: "Account", icon: CircleUserRound, description: "View your profile and contact details." },
    ],
  },
  {
    title: "Farm operations",
    modules: [
      { path: "/farmcrop", title: "Farm & Crop Manager", icon: Sprout, description: "Manage farms, crops, and harvest records." },
      { path: "/master", title: "Master Data", icon: Database, description: "Maintain soil, irrigation, water, plant, and crop records." },
      { path: "/diseases", title: "Disease & Remedies", icon: Stethoscope, description: "Manage crop disease information and remedies." },
      { path: "/subsidies", title: "Subsidies", icon: Coins, description: "Manage government subsidy programmes." },
    ],
  },
  {
    title: "Marketplace",
    modules: [
      { path: "/retail-manager", title: "Retail Manager", icon: Store, description: "Manage retailers and their products." },
      { path: "/marketplace-management", title: "Marketplace Explorer", icon: ShoppingBasket, description: "Review marketplace listings and availability." },
    ],
  },
  {
    title: "Reports & support",
    modules: [
      { path: "/reports", title: "Detection Reports", icon: BarChart3, description: "View and analyse crop detection reports." },
      { path: "/visitor-analytics", title: "Visitor Analytics", icon: BarChart3, description: "See how often people visit the AGRHI website and open the mobile app." },
      { path: "/content-moderation", title: "Content Moderation", icon: ShieldAlert, description: "Review reported content and accounts." },
      { path: "/feedback", title: "Feedback & Requests", icon: MessageSquare, description: "Review messages and support requests." },
    ],
  },
];

export const ADMIN_MODULES = ADMIN_GROUPS.flatMap(({ title, modules }) =>
  modules.map((module) => ({ ...module, group: title })),
);
