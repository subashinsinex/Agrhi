import { Component } from "react";
import ErrorPage from "./ErrorPage";

export default class AppErrorBoundary extends Component {
  state = { failed: false };

  static getDerivedStateFromError() {
    return { failed: true };
  }

  render() {
    return this.state.failed ? <ErrorPage /> : this.props.children;
  }
}
