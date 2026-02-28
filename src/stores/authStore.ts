import { create } from 'zustand'
import { persist } from 'zustand/middleware'
import type { User } from '@/types'

interface AuthState {
user: User | null
token: string | null
isAuthenticated: boolean
setAuth: (user: User, token: string) => void
setUser: (user: User) => void
logout: () => void
}

export const useAuthStore = create<AuthState>()(
persist(
(set) => ({
user: null,
token: null,
isAuthenticated: false,

  setAuth: (user: User, token: string) => {  
    localStorage.setItem('olli_jwt', token)  
    set({ user, token, isAuthenticated: true })  
  },

  setUser: (user: User) => {  
    set({ user })  
  },

  logout: () => {  
    localStorage.removeItem('olli_jwt')  
    set({ user: null, token: null, isAuthenticated: false })  
  },  
}),  
{  
  name: 'olli-auth',  
  partialize: (state) => ({  
    user: state.user,  
    token: state.token,  
    isAuthenticated: state.isAuthenticated,  
  }),  
}  
)
)

