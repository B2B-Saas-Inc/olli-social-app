import { create } from 'zustand'
import { persist } from 'zustand/middleware'
import type { Workspace } from '@/types'

interface WorkspaceState {
currentWorkspace: Workspace | null
workspaces: Workspace[]
setCurrentWorkspace: (workspace: Workspace) => void
setWorkspaces: (workspaces: Workspace[]) => void
clearWorkspaces: () => void
}

export const useWorkspaceStore = create<WorkspaceState>()(
persist(
(set) => ({
currentWorkspace: null,
workspaces: [],

  setCurrentWorkspace: (workspace: Workspace) => {  
    set({ currentWorkspace: workspace })  
  },

  setWorkspaces: (workspaces: Workspace[]) => {  
    set({ workspaces })  
  },

  clearWorkspaces: () => {  
    set({ currentWorkspace: null, workspaces: [] })  
  },  
}),  
{  
  name: 'olli-workspace',  
  partialize: (state) => ({  
    currentWorkspace: state.currentWorkspace,  
    workspaces: state.workspaces,  
  }),  
}  
)
)

