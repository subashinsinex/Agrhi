import { lazy, Suspense } from "react";
import { matchPath, Routes, Route, useLocation } from "react-router-dom";
import { ADMIN_MODULES } from "./data/adminModules";
import ProtectedRoute from "./components/protectedRoute";
import { DELETE_ACCOUNT_PATH, PRIVACY_PATH, PROJECT_PAGES } from "./data/publicPages";
import useWebsiteAnalytics from "./hooks/useWebsiteAnalytics";

const AdminWorkspace = lazy(() => import("./components/admin/AdminWorkspace"));
const LoginForm = lazy(() => import("./components/LoginForm"));
const Dashboard = lazy(() => import("./components/dashboard"));
const VisitorAnalytics = lazy(() => import("./components/admin/VisitorAnalytics"));
const UserManage = lazy(() => import("./components/userManage"));
const Subsidies = lazy(() => import("./components/subsidies"));
const FarmCrop = lazy(() => import("./components/farmCrop"));
const Master = lazy(() => import("./components/master"));
const Disease = lazy(() => import("./components/disease"));
const Report = lazy(() => import("./components/report"));
const ContentModeration = lazy(() => import("./components/contentModeration"));
const Feedback = lazy(() => import("./components/feedback"));
const RetailManager = lazy(() => import("./components/retailManager"));
const MarketPlaceManagement = lazy(() => import("./components/marketPlaceManagement"));
const Account = lazy(() => import("./components/account"));
const ResetPassword = lazy(() => import("./components/resetPassword"));
const DeleteAccount = lazy(() => import("./components/deleteAccount"));
const Privacy = lazy(() => import("./components/privacy"));
const Home = lazy(() => import("./components/home"));
const PublicSite = lazy(() => import("./components/public/PublicSite"));
const ProjectPage = lazy(() => import("./components/agrhi/IntegratedAgrhiStory"));
const AgrhiBackground = lazy(() => import("./parts/background"));
const NotFound = lazy(() => import("./components/public/NotFound"));

const LOGIN_PATH = "/login";

const adminComponents = {
  "/dashboard": Dashboard,
  "/visitor-analytics": VisitorAnalytics,
  "/userManage": UserManage,
  "/farmcrop": FarmCrop,
  "/subsidies": Subsidies,
  "/master": Master,
  "/diseases": Disease,
  "/reports": Report,
  "/content-moderation": ContentModeration,
  "/feedback": Feedback,
  "/retail-manager": RetailManager,
  "/marketplace-management": MarketPlaceManagement,
  "/account": Account,
};

function App() {
  const location = useLocation();
  const isPublicSite = location.pathname === "/" ||
    matchPath(PRIVACY_PATH, location.pathname) || matchPath(DELETE_ACCOUNT_PATH, location.pathname) ||
    PROJECT_PAGES.some(({ path }) => matchPath(path, location.pathname));
  const isAdmin = ADMIN_MODULES.some(({ path }) => matchPath(path, location.pathname));
  useWebsiteAnalytics(location.pathname, !isAdmin);
  const ContentElement = isPublicSite || isAdmin ? "div" : "main";
  const isResetPasswordPage = location.pathname.startsWith("/reset-password");

  return (
    <>
      {isResetPasswordPage && <Suspense fallback={null}><AgrhiBackground /></Suspense>}

      <div className="admin-layout">

        <ContentElement className="admin-content">

          <Suspense fallback={<div className="route-loading" role="status"><span />Loading AGRHI…</div>}>
          <Routes>
            <Route element={<PublicSite />}>
              <Route index element={<Home />} />
              {PROJECT_PAGES.map((page) => (
                <Route key={page.path} path={page.path} element={<ProjectPage key={page.key} page={page} />} />
              ))}
              <Route path={PRIVACY_PATH} element={<Privacy />} />
              <Route path={DELETE_ACCOUNT_PATH} element={<DeleteAccount />} />
            </Route>
            <Route path={LOGIN_PATH} element={<LoginForm />} />
            <Route path="/reset-password" element={<ResetPassword />} />

            <Route element={<ProtectedRoute><AdminWorkspace /></ProtectedRoute>}>
              {ADMIN_MODULES.map(({ path }) => {
                const Page = adminComponents[path];
                return <Route key={path} path={path} element={<Page />} />;
              })}
            </Route>
            <Route path="*" element={<NotFound />} />
          </Routes>
          </Suspense>
        </ContentElement>
      </div>

      <style>{`
        html,
        body,
        #root {
          min-height: 100%;
          margin: 0;
          padding: 0;
          font-family: "Inter", sans-serif;
          overflow-x: hidden;
        }

        .admin-layout {
          min-height: 100dvh;
          display: flex;
          background: transparent;
        }

        .route-loading {
          min-height: 55vh;
          display: grid;
          place-content: center;
          gap: 12px;
          color: #07551f;
          font-size: 13px;
          font-weight: 700;
          text-align: center;
        }

        .route-loading span {
          width: 34px;
          height: 34px;
          margin: auto;
          border: 3px solid #dce6da;
          border-top-color: #2f7d1f;
          border-radius: 50%;
          animation: route-spin 0.8s linear infinite;
        }

        @keyframes route-spin { to { transform: rotate(360deg); } }

        .admin-content {
          flex: 1;
          box-sizing: border-box;
          min-width: 0;
          background: transparent;
        }

      `}</style>
    </>
  );
}

export default App;
