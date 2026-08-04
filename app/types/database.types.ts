export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

export interface Database {
  public: {
    Tables: {
      empresas: {
        Row: {
          id: string
          nome: string
          nome_dois: string | null
          nome_abrev: string | null
          created_at: string
        }
        Insert: {
          id?: string
          nome: string
          nome_dois?: string | null
          nome_abrev?: string | null
          created_at?: string
        }
        Update: {
          id?: string
          nome?: string
          nome_dois?: string | null
          nome_abrev?: string | null
          created_at?: string
        }
        Relationships: []
      }
      terminais: {
        Row: {
          id: string
          nome: string
          nome_dois: string | null
          cidade: string | null
          created_at: string
        }
        Insert: {
          id?: string
          nome: string
          nome_dois?: string | null
          cidade?: string | null
          created_at?: string
        }
        Update: {
          id?: string
          nome?: string
          nome_dois?: string | null
          cidade?: string | null
          created_at?: string
        }
        Relationships: []
      }
      filiais: {
        Row: {
          id: string
          nome: string
          terminal_id: string | null
          created_at: string
        }
        Insert: {
          id?: string
          nome: string
          terminal_id?: string | null
          created_at?: string
        }
        Update: {
          id?: string
          nome?: string
          terminal_id?: string | null
          created_at?: string
        }
        Relationships: []
      }
      relacoes_terminais: {
        Row: {
          id: string
          terminal_id: string
          empresa_id: string
        }
        Insert: {
          id?: string
          terminal_id: string
          empresa_id: string
        }
        Update: {
          id?: string
          terminal_id?: string
          empresa_id?: string
        }
        Relationships: []
      }
      usuarios: {
        Row: {
          id: string
          nome: string
          nome_apelido: string | null
          email: string
          celular: string | null
          funcao: string | null
          nivel: number
          empresa_id: string | null
          terminal_id: string | null
          filial_id: string | null
          senha_temporaria: boolean
          layout: number
          status: string
          created_at: string
          updated_at: string
        }
        Insert: {
          id: string
          nome: string
          nome_apelido?: string | null
          email: string
          celular?: string | null
          funcao?: string | null
          nivel?: number
          empresa_id?: string | null
          terminal_id?: string | null
          filial_id?: string | null
          senha_temporaria?: boolean
          layout?: number
          status?: string
          created_at?: string
          updated_at?: string
        }
        Update: {
          id?: string
          nome?: string
          nome_apelido?: string | null
          email?: string
          celular?: string | null
          funcao?: string | null
          nivel?: number
          empresa_id?: string | null
          terminal_id?: string | null
          filial_id?: string | null
          senha_temporaria?: boolean
          layout?: number
          status?: string
          created_at?: string
          updated_at?: string
        }
        Relationships: []
      }
      cards: {
        Row: {
          id: string
          tipo: string
          titulo: string
          sessao: string
          descricao: string | null
          icone: string | null
          ordem: number
          ativo: boolean
        }
        Insert: {
          id?: string
          tipo: string
          titulo: string
          sessao: string
          descricao?: string | null
          icone?: string | null
          ordem?: number
          ativo?: boolean
        }
        Update: {
          id?: string
          tipo?: string
          titulo?: string
          sessao?: string
          descricao?: string | null
          icone?: string | null
          ordem?: number
          ativo?: boolean
        }
        Relationships: []
      }
      permissoes: {
        Row: {
          id: string
          id_usuario: string
          id_sessao: string
          permitido: boolean
        }
        Insert: {
          id?: string
          id_usuario: string
          id_sessao: string
          permitido?: boolean
        }
        Update: {
          id?: string
          id_usuario?: string
          id_sessao?: string
          permitido?: boolean
        }
        Relationships: []
      }
      relacoes_cards_favoritos: {
        Row: {
          id: string
          usuario_id: string
          card_id: string
        }
        Insert: {
          id?: string
          usuario_id: string
          card_id: string
        }
        Update: {
          id?: string
          usuario_id?: string
          card_id?: string
        }
        Relationships: []
      }
      cadastros_pendentes: {
        Row: {
          id: string
          nome: string
          nome_apelido: string | null
          email: string
          celular: string | null
          funcao: string | null
          empresa: string | null
          terminal: string | null
          status: string
          time_bucket: number | null
          client_id: string | null
          created_at: string
        }
        Insert: {
          id?: string
          nome: string
          nome_apelido?: string | null
          email: string
          celular?: string | null
          funcao?: string | null
          empresa?: string | null
          terminal?: string | null
          status?: string
          time_bucket?: number | null
          client_id?: string | null
          created_at?: string
        }
        Update: {
          id?: string
          nome?: string
          nome_apelido?: string | null
          email?: string
          celular?: string | null
          funcao?: string | null
          empresa?: string | null
          terminal?: string | null
          status?: string
          time_bucket?: number | null
          client_id?: string | null
          created_at?: string
        }
        Relationships: []
      }
    }
    Views: Record<string, never>
    Functions: {
      current_user_nivel: {
        Args: Record<string, never>
        Returns: number
      }
      is_admin: {
        Args: Record<string, never>
        Returns: boolean
      }
    }
    Enums: Record<string, never>
    CompositeTypes: Record<string, never>
  }
}
