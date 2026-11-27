import React from 'react';
import ReactDOM from 'react-dom/client';
import App from './App';
import { SERVER_ADDR } from './constant';
import { BrowserRouter } from 'react-router-dom';


const root = ReactDOM.createRoot(document.getElementById('root'));
root.render(
  SERVER_ADDR ? (
    <BrowserRouter>
      <App />
    </BrowserRouter>
  ) : (
    <main role="alert">AGRHI is temporarily unavailable. Please try again later.</main>
  )
);
