import React from 'react';
import ReactDOM from 'react-dom/client';
import App from './App';
import { SERVER_ADDR } from './constant';
import { BrowserRouter } from 'react-router-dom';
import AppErrorBoundary from './components/public/AppErrorBoundary';
import ErrorPage from './components/public/ErrorPage';


const root = ReactDOM.createRoot(document.getElementById('root'));
root.render(
  <AppErrorBoundary>
    {SERVER_ADDR ? (
      <BrowserRouter>
        <App />
      </BrowserRouter>
    ) : (
      <ErrorPage unavailable />
    )}
  </AppErrorBoundary>
);
