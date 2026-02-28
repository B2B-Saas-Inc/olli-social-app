import { LogOut, User as UserIcon, Shield } from 'lucide-react'
import { useNavigate, Link } from 'react-router-dom'
import { useAuth } from '@/hooks/useAuth'
import { useAuthStore } from '@/stores/authStore'
import { useWorkspaceStore } from '@/stores/workspaceStore'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import {
DropdownMenu, DropdownMenuContent, DropdownMenuItem,
DropdownMenuLabel, DropdownMenuSeparator, DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu'
import { NotificationBell } from './NotificationBell'
import { getInitials } from '@/lib/utils'

export function Topbar() {
const { logout } = useAuth()
const user = useAuthStore((s) => s.user)
const { currentWorkspace } = useWorkspaceStore()
const navigate = useNavigate()

return (
<header className="flex h-16 items-center justify-between border-b border-border bg-white px-6">
<div className="flex-1" />

  <div className="flex items-center gap-4">  
    <NotificationBell />

    <DropdownMenu>  
      <DropdownMenuTrigger asChild>  
        <button className="flex items-center gap-2 rounded-full focus:outline-none focus:ring-2 focus:ring-ring focus:ring-offset-2">  
          <Avatar className="h-8 w-8">  
            <AvatarImage src={user?.photo_url || undefined} alt={user?.display_name || ''} />  
            <AvatarFallback className="text-xs">  
              {getInitials(user?.display_name || user?.email)}  
            </AvatarFallback>  
          </Avatar>  
        </button>  
      </DropdownMenuTrigger>  
      <DropdownMenuContent align="end" className="w-56">  
        <DropdownMenuLabel>  
          <div className="flex flex-col space-y-1">  
            <p className="text-sm font-medium">{user?.display_name || 'User'}</p>  
            <p className="text-xs text-muted-foreground">{user?.email}</p>  
          </div>  
        </DropdownMenuLabel>  
        <DropdownMenuSeparator />  
        <DropdownMenuItem onClick={() => navigate(`/app/${currentWorkspace?.slug}/settings`)}>  
          <UserIcon className="mr-2 h-4 w-4" />  
          Settings  
        </DropdownMenuItem>  
        {user?.superadmin && (  
          <DropdownMenuItem asChild>  
            <Link to="/superadmin">  
              <Shield className="mr-2 h-4 w-4" />  
              Super Admin  
            </Link>  
          </DropdownMenuItem>  
        )}  
        <DropdownMenuSeparator />  
        <DropdownMenuItem onClick={logout}>  
          <LogOut className="mr-2 h-4 w-4" />  
          Log out  
        </DropdownMenuItem>  
      </DropdownMenuContent>  
    </DropdownMenu>  
  </div>  
</header>  
)
}

