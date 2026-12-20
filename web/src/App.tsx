import { Provider } from 'react-redux'
import { createBrowserRouter, Navigate, RouterProvider } from 'react-router'
import { store } from './app/store'
import Shell from './components/Shell'
import WorldGate from './components/WorldGate'
import { Empty } from './components/ui'
import Duplicates from './pages/customer/Duplicates'
import Incidents from './pages/customer/Incidents'
import Overview from './pages/customer/Overview'
import Recovery from './pages/customer/Recovery'
import TransactionDetail from './pages/customer/TransactionDetail'
import Transactions from './pages/customer/Transactions'
import Audit from './pages/ops/Audit'
import CustomerDetail from './pages/ops/CustomerDetail'
import Customers from './pages/ops/Customers'
import Dashboard from './pages/ops/Dashboard'
import Events from './pages/ops/Events'
import OpsIncidents from './pages/ops/Incidents'
import Tasks from './pages/ops/Tasks'

const router = createBrowserRouter([
  {
    path: '/',
    element: <Shell />,
    children: [
      { index: true, element: <Navigate to="/overview" replace /> },
      { path: 'overview', element: <Overview /> },
      { path: 'incidents', element: <Incidents /> },
      { path: 'transactions', element: <Transactions /> },
      { path: 'transactions/:id', element: <TransactionDetail /> },
      { path: 'duplicates', element: <Duplicates /> },
      { path: 'recovery', element: <Recovery /> },
      { path: 'ops', element: <Dashboard /> },
      { path: 'ops/incidents', element: <OpsIncidents /> },
      { path: 'ops/customers', element: <Customers /> },
      { path: 'ops/customers/:id', element: <CustomerDetail /> },
      { path: 'ops/tasks', element: <Tasks /> },
      { path: 'ops/events', element: <Events /> },
      { path: 'ops/audit', element: <Audit /> },
      { path: '*', element: <Empty title="Page not found" /> },
    ],
  },
])

export default function App() {
  return (
    <Provider store={store}>
      <WorldGate>
        <RouterProvider router={router} />
      </WorldGate>
    </Provider>
  )
}
