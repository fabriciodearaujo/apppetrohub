import type { EventoAuditoria } from '../utils/auditoria'
import type { VeederTank } from '../../shared/veeder'
import type { ValidacaoTanque, PontoTelemetria } from '../utils/tanquesAoVivo'
import type { Cliente } from '../utils/clientes'
import type { PedidoVenda, ProgramacaoPedido, HistoricoPedido } from '../utils/pedidosVenda'

export type Json
  = | string
    | number
    | boolean
    | null
    | { [key: string]: Json | undefined }
    | Json[]

export type ConsultaAnpRegistro = {
  id: string
  usuario_id: string
  cliente_id: string
  cliente_referencia: string
  cnpj: string
  consultado_em: string
  movimentacao_id: string | null
  resultado: Json
  resposta: Json
}

export interface Database {
  public: {
    Tables: {
      telemetria_tanques: { Row: ValidacaoTanque, Insert: never, Update: never, Relationships: [] }
      telemetria_coletores: {
        Row: { id: string, terminal_id: string, nome: string, ativo: boolean, token_hash: string, criado_por: string, created_at: string }
        Insert: { terminal_id: string, nome: string, token_hash: string, criado_por: string }
        Update: { ativo?: boolean }
        Relationships: []
      }
      telemetria_leituras: {
        Row: { id: string, coletor_id: string, terminal_id: string, coletado_em: string, recebido_em: string, relogio_equipamento: string, tanques: VeederTank[], relatorio: string }
        Insert: { id: string, coletor_id: string, terminal_id: string, coletado_em: string, relogio_equipamento: string, tanques: VeederTank[], relatorio: string }
        Update: never
        Relationships: []
      }
      anp_consultas: { Row: ConsultaAnpRegistro, Insert: Omit<ConsultaAnpRegistro, 'id'>, Update: never, Relationships: [] }
      clientes: { Row: Cliente, Insert: Partial<Cliente> & Pick<Cliente, 'codigo' | 'nome'>, Update: Partial<Cliente>, Relationships: [] }
      pedidos_venda: { Row: PedidoVenda, Insert: never, Update: never, Relationships: [] }
      pedidos_venda_historico: { Row: HistoricoPedido, Insert: never, Update: never, Relationships: [] }
      pedidos_venda_programacoes: { Row: ProgramacaoPedido, Insert: never, Update: never, Relationships: [] }
      auditoria_eventos: {
        Row: EventoAuditoria
        Insert: never
        Update: never
        Relationships: []
      }
      empresas: {
        Row: {
          id: string
          nome: string
          nome_dois: string | null
          nome_abrev: string | null
          ativo: boolean
          created_at: string
        }
        Insert: {
          id?: string
          nome: string
          nome_dois?: string | null
          nome_abrev?: string | null
          ativo?: boolean
          created_at?: string
        }
        Update: {
          id?: string
          nome?: string
          nome_dois?: string | null
          nome_abrev?: string | null
          ativo?: boolean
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
          modo_produtos_compostos: string
          ativo: boolean
          created_at: string
        }
        Insert: {
          id?: string
          nome: string
          nome_dois?: string | null
          cidade?: string | null
          modo_produtos_compostos?: string
          ativo?: boolean
          created_at?: string
        }
        Update: {
          id?: string
          nome?: string
          nome_dois?: string | null
          cidade?: string | null
          modo_produtos_compostos?: string
          ativo?: boolean
          created_at?: string
        }
        Relationships: []
      }
      filiais: {
        Row: {
          id: string
          nome: string
          terminal_id: string | null
          ativo: boolean
          created_at: string
        }
        Insert: {
          id?: string
          nome: string
          terminal_id?: string | null
          ativo?: boolean
          created_at?: string
        }
        Update: {
          id?: string
          nome?: string
          terminal_id?: string | null
          ativo?: boolean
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
      usuario_terminais: {
        Row: {
          usuario_id: string
          terminal_id: string
          created_at: string
        }
        Insert: {
          usuario_id: string
          terminal_id: string
          created_at?: string
        }
        Update: {
          usuario_id?: string
          terminal_id?: string
          created_at?: string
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
      transportadoras: {
        Row: {
          id: string
          nome: string
          nome_dois: string | null
          cnpj: string | null
          inscricao_estadual: string | null
          telefone_um: string | null
          telefone_dois: string | null
          situacao: string
          created_at: string
          updated_at: string
        }
        Insert: {
          id?: string
          nome: string
          nome_dois?: string | null
          cnpj?: string | null
          inscricao_estadual?: string | null
          telefone_um?: string | null
          telefone_dois?: string | null
          situacao?: string
          created_at?: string
          updated_at?: string
        }
        Update: {
          id?: string
          nome?: string
          nome_dois?: string | null
          cnpj?: string | null
          inscricao_estadual?: string | null
          telefone_um?: string | null
          telefone_dois?: string | null
          situacao?: string
          created_at?: string
          updated_at?: string
        }
        Relationships: []
      }
      veiculos: {
        Row: {
          id: string
          placa: string
          renavam: string | null
          tanques: number[]
          transportadora_id: string | null
          tipo: string
          status: string
          cipp: string | null
          civ: string | null
          afericao: string | null
          tacografo: string | null
          aet_fed: string | null
          aet_ba: string | null
          aet_go: string | null
          aet_al: string | null
          aet_mg: string | null
          created_at: string
          updated_at: string
        }
        Insert: {
          id?: string
          placa: string
          renavam?: string | null
          tanques?: number[]
          transportadora_id?: string | null
          tipo?: string
          status?: string
          cipp?: string | null
          civ?: string | null
          afericao?: string | null
          tacografo?: string | null
          aet_fed?: string | null
          aet_ba?: string | null
          aet_go?: string | null
          aet_al?: string | null
          aet_mg?: string | null
          created_at?: string
          updated_at?: string
        }
        Update: {
          id?: string
          placa?: string
          renavam?: string | null
          tanques?: number[]
          transportadora_id?: string | null
          tipo?: string
          status?: string
          cipp?: string | null
          civ?: string | null
          afericao?: string | null
          tacografo?: string | null
          aet_fed?: string | null
          aet_ba?: string | null
          aet_go?: string | null
          aet_al?: string | null
          aet_mg?: string | null
          created_at?: string
          updated_at?: string
        }
        Relationships: []
      }
      motoristas: {
        Row: {
          id: string
          nome: string
          nome_dois: string | null
          cpf: string | null
          cnh: string | null
          categoria: string | null
          telefone: string | null
          telefone_dois: string | null
          transportadora_id: string | null
          situacao: string
          created_at: string
          updated_at: string
        }
        Insert: {
          id?: string
          nome: string
          nome_dois?: string | null
          cpf?: string | null
          cnh?: string | null
          categoria?: string | null
          telefone?: string | null
          telefone_dois?: string | null
          transportadora_id?: string | null
          situacao?: string
          created_at?: string
          updated_at?: string
        }
        Update: {
          id?: string
          nome?: string
          nome_dois?: string | null
          cpf?: string | null
          cnh?: string | null
          categoria?: string | null
          telefone?: string | null
          telefone_dois?: string | null
          transportadora_id?: string | null
          situacao?: string
          created_at?: string
          updated_at?: string
        }
        Relationships: []
      }
      conjuntos: {
        Row: {
          id: string
          motorista_id: string | null
          cavalo_id: string | null
          reboque_um_id: string | null
          reboque_dois_id: string | null
          capacidade_total: number | null
          observacao: string | null
          created_at: string
          updated_at: string
        }
        Insert: {
          id?: string
          motorista_id?: string | null
          cavalo_id?: string | null
          reboque_um_id?: string | null
          reboque_dois_id?: string | null
          capacidade_total?: number | null
          observacao?: string | null
          created_at?: string
          updated_at?: string
        }
        Update: {
          id?: string
          motorista_id?: string | null
          cavalo_id?: string | null
          reboque_um_id?: string | null
          reboque_dois_id?: string | null
          capacidade_total?: number | null
          observacao?: string | null
          created_at?: string
          updated_at?: string
        }
        Relationships: []
      }
      produtos: {
        Row: {
          id: string
          nome: string
          nome_dois: string | null
          codigo: string | null
          ativo: boolean
          tabela_alcool: boolean
          coeficiente_expansao_cacl: number | null
          metodo_correcao_cacl: 'coeficiente_operacional' | 'tabela_petroleo'
          coeficiente_expansao_saida: number | null
          metodo_media_temperatura_saida: string
          aditivo: boolean
          permite_compra: boolean
          permite_venda: boolean
          permite_transferencia: boolean
          venda_direta: boolean
          created_at: string
        }
        Insert: {
          id?: string
          nome: string
          nome_dois?: string | null
          codigo?: string | null
          ativo?: boolean
          tabela_alcool?: boolean
          coeficiente_expansao_cacl?: number | null
          metodo_correcao_cacl?: 'coeficiente_operacional' | 'tabela_petroleo'
          coeficiente_expansao_saida?: number | null
          metodo_media_temperatura_saida?: string
          aditivo?: boolean
          permite_compra?: boolean
          permite_venda?: boolean
          permite_transferencia?: boolean
          venda_direta?: boolean
          created_at?: string
        }
        Update: {
          id?: string
          nome?: string
          nome_dois?: string | null
          codigo?: string | null
          ativo?: boolean
          tabela_alcool?: boolean
          coeficiente_expansao_cacl?: number | null
          metodo_correcao_cacl?: 'coeficiente_operacional' | 'tabela_petroleo'
          coeficiente_expansao_saida?: number | null
          metodo_media_temperatura_saida?: string
          aditivo?: boolean
          permite_compra?: boolean
          permite_venda?: boolean
          permite_transferencia?: boolean
          venda_direta?: boolean
          created_at?: string
        }
        Relationships: []
      }
      produto_composicoes: {
        Row: {
          id: string
          produto_id: string
          vigencia_inicio: string
          vigencia_fim: string | null
          ativo: boolean
          created_at: string
          updated_at: string
        }
        Insert: {
          id?: string
          produto_id: string
          vigencia_inicio: string
          vigencia_fim?: string | null
          ativo?: boolean
          created_at?: string
          updated_at?: string
        }
        Update: {
          id?: string
          produto_id?: string
          vigencia_inicio?: string
          vigencia_fim?: string | null
          ativo?: boolean
          created_at?: string
          updated_at?: string
        }
        Relationships: []
      }
      produto_composicao_itens: {
        Row: {
          id: string
          composicao_id: string
          componente_produto_id: string
          percentual: number
          ordem: number
          created_at: string
        }
        Insert: {
          id?: string
          composicao_id: string
          componente_produto_id: string
          percentual: number
          ordem?: number
          created_at?: string
        }
        Update: {
          id?: string
          composicao_id?: string
          componente_produto_id?: string
          percentual?: number
          ordem?: number
          created_at?: string
        }
        Relationships: []
      }
      presets: {
        Row: {
          id: string
          preset_ref: string
          produto_id: string
          terminal_id: string
          ativo: boolean
          created_at: string
        }
        Insert: {
          id?: string
          preset_ref: string
          produto_id: string
          terminal_id: string
          ativo?: boolean
          created_at?: string
        }
        Update: {
          id?: string
          preset_ref?: string
          produto_id?: string
          terminal_id?: string
          ativo?: boolean
          created_at?: string
        }
        Relationships: []
      }
      preset_registro: {
        Row: {
          id: string
          preset_id: string | null
          produto_id: string | null
          terminal_id: string | null
          usuario_id: string | null
          data_mov: string
          tipo_registro: string
          sd_inicial: number | null
          sd_final: number | null
          saida_registrada: number | null
          total_saida_presets: number | null
          total_orp: number | null
          diferenca: number | null
          compl_carga: number | null
          compl_descarga: number | null
          consumo: number | null
          afericao: number | null
          diferenca_real: number | null
          observacoes: string | null
          created_at: string
        }
        Insert: {
          id?: string
          preset_id?: string | null
          produto_id?: string | null
          terminal_id?: string | null
          usuario_id?: string | null
          data_mov?: string
          tipo_registro?: string
          sd_inicial?: number | null
          sd_final?: number | null
          saida_registrada?: number | null
          total_saida_presets?: number | null
          total_orp?: number | null
          diferenca?: number | null
          compl_carga?: number | null
          compl_descarga?: number | null
          consumo?: number | null
          afericao?: number | null
          diferenca_real?: number | null
          observacoes?: string | null
          created_at?: string
        }
        Update: {
          id?: string
          preset_id?: string | null
          produto_id?: string | null
          terminal_id?: string | null
          usuario_id?: string | null
          data_mov?: string
          tipo_registro?: string
          sd_inicial?: number | null
          sd_final?: number | null
          saida_registrada?: number | null
          total_saida_presets?: number | null
          total_orp?: number | null
          diferenca?: number | null
          compl_carga?: number | null
          compl_descarga?: number | null
          consumo?: number | null
          afericao?: number | null
          diferenca_real?: number | null
          observacoes?: string | null
          created_at?: string
        }
        Relationships: []
      }
      ajuda: {
        Row: {
          id: string
          usuario_id: string | null
          titulo: string | null
          texto: string
          status: string
          n_controle: string | null
          previsao: string | null
          data_criacao: string
          created_at: string
          updated_at: string
        }
        Insert: {
          id?: string
          usuario_id?: string | null
          titulo?: string | null
          texto: string
          status?: string
          n_controle?: string | null
          previsao?: string | null
          data_criacao?: string
          created_at?: string
          updated_at?: string
        }
        Update: {
          id?: string
          usuario_id?: string | null
          titulo?: string | null
          texto?: string
          status?: string
          n_controle?: string | null
          previsao?: string | null
          data_criacao?: string
          created_at?: string
          updated_at?: string
        }
        Relationships: []
      }
      temp_e_dens: {
        Row: {
          id: string
          data_hora_medicao: string
          temp_amostra: number
          densid_obs: number
          temp_ct: number
          placa: string | null
          produto_id: string
          terminal_id: string
          usuario_id: string | null
          escopo: string
          etapa: string
          ordem_id: string | null
          movimentacao_id: string | null
          status: string
          validade_ate: string
          densidade_20c: number
          fator_correcao: number
          medicoes_compartimentos: Json
          cancelada_em: string | null
          cancelada_por: string | null
          motivo_cancelamento: string | null
          created_at: string
        }
        Insert: {
          id?: string
          data_hora_medicao?: string
          temp_amostra: number
          densid_obs: number
          temp_ct: number
          placa?: string | null
          produto_id: string
          terminal_id: string
          usuario_id?: string | null
          escopo?: string
          etapa?: string
          ordem_id?: string | null
          movimentacao_id?: string | null
          status?: string
          validade_ate: string
          densidade_20c: number
          fator_correcao: number
          medicoes_compartimentos?: Json
          cancelada_em?: string | null
          cancelada_por?: string | null
          motivo_cancelamento?: string | null
          created_at?: string
        }
        Update: {
          id?: string
          data_hora_medicao?: string
          temp_amostra?: number | null
          densid_obs?: number | null
          temp_ct?: number | null
          placa?: string | null
          produto_id?: string | null
          terminal_id?: string | null
          usuario_id?: string | null
          escopo?: string
          etapa?: string
          ordem_id?: string | null
          movimentacao_id?: string | null
          status?: string
          validade_ate?: string
          densidade_20c?: number
          fator_correcao?: number
          medicoes_compartimentos?: Json
          cancelada_em?: string | null
          cancelada_por?: string | null
          motivo_cancelamento?: string | null
          created_at?: string
        }
        Relationships: []
      }
      arquivos_download: {
        Row: {
          id: string
          nome: string
          descricao: string | null
          url: string
          tipo: string | null
          tamanho: string | null
          ativo: boolean
          ordem: number
          created_at: string
        }
        Insert: {
          id?: string
          nome: string
          descricao?: string | null
          url: string
          tipo?: string | null
          tamanho?: string | null
          ativo?: boolean
          ordem?: number
          created_at?: string
        }
        Update: {
          id?: string
          nome?: string
          descricao?: string | null
          url?: string
          tipo?: string | null
          tamanho?: string | null
          ativo?: boolean
          ordem?: number
          created_at?: string
        }
        Relationships: []
      }
      tanques: {
        Row: {
          id: string
          referencia: string
          capacidade: number
          lastro: number
          produto_id: string | null
          terminal_id: string | null
          status: string
          created_at: string
          updated_at: string
        }
        Insert: {
          id?: string
          referencia: string
          capacidade?: number
          lastro?: number
          produto_id?: string | null
          terminal_id?: string | null
          status?: string
          created_at?: string
          updated_at?: string
        }
        Update: {
          id?: string
          referencia?: string
          capacidade?: number
          lastro?: number
          produto_id?: string | null
          terminal_id?: string | null
          status?: string
          created_at?: string
          updated_at?: string
        }
        Relationships: []
      }
      tabelas_arqueacao: {
        Row: {
          id: string
          tanque_id: string
          versao: number
          codigo_certificado: string | null
          data_emissao: string | null
          data_validade: string | null
          unidade_origem: string
          permite_interpolacao: boolean
          modo_interpolacao: string
          ativa: boolean
          observacoes: string | null
          created_by: string | null
          created_at: string
          updated_at: string
        }
        Insert: {
          id?: string
          tanque_id: string
          versao: number
          codigo_certificado?: string | null
          data_emissao?: string | null
          data_validade?: string | null
          unidade_origem?: string
          permite_interpolacao?: boolean
          modo_interpolacao?: string
          ativa?: boolean
          observacoes?: string | null
          created_by?: string | null
          created_at?: string
          updated_at?: string
        }
        Update: {
          id?: string
          tanque_id?: string
          versao?: number
          codigo_certificado?: string | null
          data_emissao?: string | null
          data_validade?: string | null
          unidade_origem?: string
          permite_interpolacao?: boolean
          modo_interpolacao?: string
          ativa?: boolean
          observacoes?: string | null
          created_by?: string | null
          created_at?: string
          updated_at?: string
        }
        Relationships: []
      }
      pontos_arqueacao: {
        Row: {
          id: string
          tabela_id: string
          altura_mm: number
          volume_l: number
          created_at: string
        }
        Insert: {
          id?: string
          tabela_id: string
          altura_mm: number
          volume_l: number
          created_at?: string
        }
        Update: {
          id?: string
          tabela_id?: string
          altura_mm?: number
          volume_l?: number
          created_at?: string
        }
        Relationships: []
      }
      ordens: {
        Row: {
          id: string
          empresa_id: string | null
          filial_id: string | null
          usuario_id: string | null
          tipo: string
          data_ordem: string
          terminal_id_orig: string | null
          terminal_id_dest: string | null
          created_at: string
          n_controle: number | null
          veic_parcial: boolean
          status_term_orig: string
          status_term_dest: string
          posicao_fila: string | null
          terminal_id: string | null
        }
        Insert: {
          id?: string
          empresa_id?: string | null
          filial_id?: string | null
          usuario_id?: string | null
          tipo?: string
          data_ordem?: string
          terminal_id_orig?: string | null
          terminal_id_dest?: string | null
          created_at?: string
          n_controle?: number | null
          veic_parcial?: boolean
          status_term_orig?: string
          status_term_dest?: string
          posicao_fila?: string | null
          terminal_id?: string | null
        }
        Update: {
          id?: string
          empresa_id?: string | null
          filial_id?: string | null
          usuario_id?: string | null
          tipo?: string
          data_ordem?: string
          terminal_id_orig?: string | null
          terminal_id_dest?: string | null
          created_at?: string
          n_controle?: number | null
          veic_parcial?: boolean
          status_term_orig?: string
          status_term_dest?: string
          posicao_fila?: string | null
          terminal_id?: string | null
        }
        Relationships: []
      }
      aditivo_insumos: {
        Row: {
          id: string
          codigo: string
          nome: string
          frasco_ml: number
          ativo: boolean
        }
        Insert: {
          id?: string
          codigo: string
          nome: string
          frasco_ml?: number
          ativo?: boolean
        }
        Update: {
          id?: string
          codigo?: string
          nome?: string
          frasco_ml?: number
          ativo?: boolean
        }
        Relationships: []
      }
      aditivo_regras: {
        Row: {
          produto_id: string
          insumo_id: string
          dose_ml_por_1000_l: number
          padrao_aditivado: boolean
          ativo: boolean
        }
        Insert: {
          produto_id: string
          insumo_id: string
          dose_ml_por_1000_l: number
          padrao_aditivado?: boolean
          ativo?: boolean
        }
        Update: {
          produto_id?: string
          insumo_id?: string
          dose_ml_por_1000_l?: number
          padrao_aditivado?: boolean
          ativo?: boolean
        }
        Relationships: []
      }
      aditivo_lancamentos: {
        Row: {
          id: string
          terminal_id: string
          insumo_id: string
          empresa_id: string | null
          movimentacao_id: string | null
          analise_id: string | null
          tipo: string
          quantidade_l: number
          volume_carregado_l: number | null
          dose_ml_por_1000_l: number | null
          observacoes: string | null
          usuario_id: string | null
          created_at: string
        }
        Insert: {
          id?: string
          terminal_id: string
          insumo_id: string
          empresa_id?: string | null
          movimentacao_id?: string | null
          analise_id?: string | null
          tipo: string
          quantidade_l: number
          volume_carregado_l?: number | null
          dose_ml_por_1000_l?: number | null
          observacoes?: string | null
          usuario_id?: string | null
          created_at?: string
        }
        Update: {
          id?: string
          terminal_id?: string
          insumo_id?: string
          empresa_id?: string | null
          movimentacao_id?: string | null
          analise_id?: string | null
          tipo?: string
          quantidade_l?: number
          volume_carregado_l?: number | null
          dose_ml_por_1000_l?: number | null
          observacoes?: string | null
          usuario_id?: string | null
          created_at?: string
        }
        Relationships: []
      }
      movimentacoes: {
        Row: {
          id: string
          anp_consulta_id: string | null
          ordem_id: string | null
          tipo_op: string
          aditivado: boolean
          produto_id: string | null
          qtd_faturada: number | null
          qtd_faturada_20: number | null
          saida_amb: number | null
          entrada_amb: number | null
          saida_vinte: number | null
          entrada_vinte: number | null
          descricao: string | null
          placa: string[] | null
          usuario_id: string | null
          empresa_id: string | null
          motorista_id: string | null
          transportadora_id: string | null
          data_mov: string
          filial_origem_id: string | null
          filial_destino_id: string | null
          filial_id: string | null
          tipo_mov: string | null
          tipo_mov_orig: string | null
          tipo_mov_dest: string | null
          terminal_orig_id: string | null
          terminal_dest_id: string | null
          created_at: string
          updated_at: string
          status_circuito_orig: string | null
          status_circuito_dest: string | null
          cliente: string | null
          forma_pagamento: string | null
          nota_fiscal: string | null
          anp: boolean
          data_carga: string | null
          seta_carregada: boolean
          valor_unit: number | null
          valor_nf: number | null
          data_descarga: string | null
          observacoes: string | null
          temperatura_declarada: number | null
          densidade_observada_declarada: number | null
          densidade_20_declarada: number | null
          fator_correcao_declarado: number | null
          n_compartimento: number | null
          compartimentos: Json
        }
        Insert: {
          id?: string
          ordem_id?: string | null
          tipo_op: string
          aditivado?: boolean
          produto_id?: string | null
          qtd_faturada?: number | null
          qtd_faturada_20?: number | null
          saida_amb?: number | null
          entrada_amb?: number | null
          saida_vinte?: number | null
          entrada_vinte?: number | null
          descricao?: string | null
          placa?: string[] | null
          usuario_id?: string | null
          empresa_id?: string | null
          motorista_id?: string | null
          transportadora_id?: string | null
          data_mov?: string
          filial_origem_id?: string | null
          filial_destino_id?: string | null
          filial_id?: string | null
          tipo_mov?: string | null
          tipo_mov_orig?: string | null
          tipo_mov_dest?: string | null
          terminal_orig_id?: string | null
          terminal_dest_id?: string | null
          created_at?: string
          updated_at?: string
          status_circuito_orig?: string | null
          status_circuito_dest?: string | null
          cliente?: string | null
          forma_pagamento?: string | null
          nota_fiscal?: string | null
          anp?: boolean
          data_carga?: string | null
          seta_carregada?: boolean
          valor_unit?: number | null
          valor_nf?: number | null
          data_descarga?: string | null
          observacoes?: string | null
          temperatura_declarada?: number | null
          densidade_observada_declarada?: number | null
          densidade_20_declarada?: number | null
          fator_correcao_declarado?: number | null
          n_compartimento?: number | null
          compartimentos?: Json
        }
        Update: {
          id?: string
          ordem_id?: string | null
          tipo_op?: string
          aditivado?: boolean
          produto_id?: string | null
          qtd_faturada?: number | null
          qtd_faturada_20?: number | null
          saida_amb?: number | null
          entrada_amb?: number | null
          saida_vinte?: number | null
          entrada_vinte?: number | null
          descricao?: string | null
          placa?: string[] | null
          usuario_id?: string | null
          empresa_id?: string | null
          motorista_id?: string | null
          transportadora_id?: string | null
          data_mov?: string
          filial_origem_id?: string | null
          filial_destino_id?: string | null
          filial_id?: string | null
          tipo_mov?: string | null
          tipo_mov_orig?: string | null
          tipo_mov_dest?: string | null
          terminal_orig_id?: string | null
          terminal_dest_id?: string | null
          created_at?: string
          updated_at?: string
          status_circuito_orig?: string | null
          status_circuito_dest?: string | null
          cliente?: string | null
          forma_pagamento?: string | null
          nota_fiscal?: string | null
          anp?: boolean
          data_carga?: string | null
          seta_carregada?: boolean
          valor_unit?: number | null
          valor_nf?: number | null
          data_descarga?: string | null
          observacoes?: string | null
          temperatura_declarada?: number | null
          densidade_observada_declarada?: number | null
          densidade_20_declarada?: number | null
          fator_correcao_declarado?: number | null
          n_compartimento?: number | null
          compartimentos?: Json
        }
        Relationships: []
      }
      notas_fiscais: {
        Row: {
          id: string
          ordem_id: string
          origem: string | null
          nota_fiscal: string | null
          data_emissao: string | null
          quantidade_amb: number | null
          quantidade_20: number | null
          produto_id: string | null
          valor_unit: number | null
          valor_nf: number | null
          created_at: string
        }
        Insert: {
          id?: string
          ordem_id: string
          origem?: string | null
          nota_fiscal?: string | null
          data_emissao?: string | null
          quantidade_amb?: number | null
          quantidade_20?: number | null
          produto_id?: string | null
          valor_unit?: number | null
          valor_nf?: number | null
          created_at?: string
        }
        Update: {
          id?: string
          ordem_id?: string
          origem?: string | null
          nota_fiscal?: string | null
          data_emissao?: string | null
          quantidade_amb?: number | null
          quantidade_20?: number | null
          produto_id?: string | null
          valor_unit?: number | null
          valor_nf?: number | null
          created_at?: string
        }
        Relationships: []
      }
      movimentacoes_tanque: {
        Row: {
          id: string
          tanque_id: string
          produto_id: string | null
          empresa_id: string | null
          terminal_id: string | null
          movimentacao_id: string | null
          data_mov: string
          descricao: string | null
          tipo_mov: string | null
          cliente: string | null
          entrada_amb: number
          entrada_vinte: number
          saida_amb: number
          saida_vinte: number
          created_at: string
          cacl_id: string | null
          bombeio_id: string | null
          estoque_final_calculado: number | null
          analise_id: string | null
        }
        Insert: {
          id?: string
          tanque_id: string
          produto_id?: string | null
          empresa_id?: string | null
          terminal_id?: string | null
          movimentacao_id?: string | null
          data_mov?: string
          descricao?: string | null
          tipo_mov?: string | null
          cliente?: string | null
          entrada_amb?: number
          entrada_vinte?: number
          saida_amb?: number
          saida_vinte?: number
          created_at?: string
          cacl_id?: string | null
          bombeio_id?: string | null
          estoque_final_calculado?: number | null
          analise_id?: string | null
        }
        Update: {
          id?: string
          tanque_id?: string
          produto_id?: string | null
          empresa_id?: string | null
          terminal_id?: string | null
          movimentacao_id?: string | null
          data_mov?: string
          descricao?: string | null
          tipo_mov?: string | null
          cliente?: string | null
          entrada_amb?: number
          entrada_vinte?: number
          saida_amb?: number
          saida_vinte?: number
          created_at?: string
          cacl_id?: string | null
          bombeio_id?: string | null
          estoque_final_calculado?: number | null
          analise_id?: string | null
        }
        Relationships: []
      }
      cacl: {
        Row: {
          id: string
          numero_controle: number | null
          data: string
          data_abertura: string | null
          tipo: string
          status: string
          produto_id: string | null
          tanque_id: string | null
          terminal_id: string | null
          empresa_id: string | null
          created_by: string | null
          horario_inicial: string | null
          altura_total_cm_inicial: number | null
          volume_ambiente_inicial: number | null
          volume_20_inicial: number | null
          temperatura_tanque_inicial: number | null
          densidade_observada_inicial: number | null
          temperatura_amostra_inicial: number | null
          densidade_20_inicial: number | null
          fator_correcao_inicial: number | null
          massa_inicial: number | null
          volume_agua_inicial: number | null
          horario_final: string | null
          altura_total_cm_final: number | null
          volume_ambiente_final: number | null
          volume_20_final: number | null
          temperatura_tanque_final: number | null
          densidade_observada_final: number | null
          temperatura_amostra_final: number | null
          densidade_20_final: number | null
          fator_correcao_final: number | null
          massa_final: number | null
          volume_agua_final: number | null
          entrada_saida_ambiente: number | null
          entrada_saida_20: number | null
          faturado_final: number | null
          diferenca_faturado: number | null
          porcentagem_diferenca: number | null
          estoque_final_calculado: number | null
          sobra_perda: number | null
          resultado_dia_ambiente: number | null
          resultado_dia_20: number | null
          estoque_fechamento_esperado_ambiente: number | null
          estoque_fechamento_esperado_20: number | null
          entradas_dia_20: number | null
          saidas_dia_20: number | null
          total_entradas: number | null
          total_saidas: number | null
          observacoes: string | null
          created_at: string
          updated_at: string
        }
        Insert: {
          id?: string
          numero_controle?: number | null
          data?: string
          data_abertura?: string | null
          tipo?: string
          status?: string
          produto_id?: string | null
          tanque_id?: string | null
          terminal_id?: string | null
          empresa_id?: string | null
          created_by?: string | null
          horario_inicial?: string | null
          altura_total_cm_inicial?: number | null
          volume_ambiente_inicial?: number | null
          volume_20_inicial?: number | null
          temperatura_tanque_inicial?: number | null
          densidade_observada_inicial?: number | null
          temperatura_amostra_inicial?: number | null
          densidade_20_inicial?: number | null
          fator_correcao_inicial?: number | null
          massa_inicial?: number | null
          volume_agua_inicial?: number | null
          horario_final?: string | null
          altura_total_cm_final?: number | null
          volume_ambiente_final?: number | null
          volume_20_final?: number | null
          temperatura_tanque_final?: number | null
          densidade_observada_final?: number | null
          temperatura_amostra_final?: number | null
          densidade_20_final?: number | null
          fator_correcao_final?: number | null
          massa_final?: number | null
          volume_agua_final?: number | null
          entrada_saida_ambiente?: number | null
          entrada_saida_20?: number | null
          faturado_final?: number | null
          diferenca_faturado?: number | null
          porcentagem_diferenca?: number | null
          estoque_final_calculado?: number | null
          sobra_perda?: number | null
          resultado_dia_ambiente?: number | null
          resultado_dia_20?: number | null
          estoque_fechamento_esperado_ambiente?: number | null
          estoque_fechamento_esperado_20?: number | null
          entradas_dia_20?: number | null
          saidas_dia_20?: number | null
          total_entradas?: number | null
          total_saidas?: number | null
          observacoes?: string | null
          created_at?: string
          updated_at?: string
        }
        Update: {
          id?: string
          numero_controle?: number | null
          data?: string
          data_abertura?: string | null
          tipo?: string
          status?: string
          produto_id?: string | null
          tanque_id?: string | null
          terminal_id?: string | null
          empresa_id?: string | null
          created_by?: string | null
          horario_inicial?: string | null
          altura_total_cm_inicial?: number | null
          volume_ambiente_inicial?: number | null
          volume_20_inicial?: number | null
          temperatura_tanque_inicial?: number | null
          densidade_observada_inicial?: number | null
          temperatura_amostra_inicial?: number | null
          densidade_20_inicial?: number | null
          fator_correcao_inicial?: number | null
          massa_inicial?: number | null
          volume_agua_inicial?: number | null
          horario_final?: string | null
          altura_total_cm_final?: number | null
          volume_ambiente_final?: number | null
          volume_20_final?: number | null
          temperatura_tanque_final?: number | null
          densidade_observada_final?: number | null
          temperatura_amostra_final?: number | null
          densidade_20_final?: number | null
          fator_correcao_final?: number | null
          massa_final?: number | null
          volume_agua_final?: number | null
          entrada_saida_ambiente?: number | null
          entrada_saida_20?: number | null
          faturado_final?: number | null
          diferenca_faturado?: number | null
          porcentagem_diferenca?: number | null
          estoque_final_calculado?: number | null
          sobra_perda?: number | null
          resultado_dia_ambiente?: number | null
          resultado_dia_20?: number | null
          estoque_fechamento_esperado_ambiente?: number | null
          estoque_fechamento_esperado_20?: number | null
          entradas_dia_20?: number | null
          saidas_dia_20?: number | null
          total_entradas?: number | null
          total_saidas?: number | null
          observacoes?: string | null
          created_at?: string
          updated_at?: string
        }
        Relationships: []
      }
      fechamentos_conversao_saida: {
        Row: {
          id: string
          cacl_id: string
          terminal_id: string
          tanque_id: string
          produto_id: string
          data: string
          periodo_inicio: string
          periodo_fim: string
          temperatura_media: number
          coeficiente: number
          fator_correcao: number
          total_ambiente: number
          total_20_anterior: number
          total_20_oficial: number
          quantidade_movimentacoes: number
          produtos_fonte: string[]
          medicoes_fonte: string[]
          metodo_media: string
          created_at: string
        }
        Insert: {
          id?: string
          cacl_id: string
          terminal_id: string
          tanque_id: string
          produto_id: string
          data: string
          periodo_inicio: string
          periodo_fim: string
          temperatura_media: number
          coeficiente: number
          fator_correcao: number
          total_ambiente: number
          total_20_anterior: number
          total_20_oficial: number
          quantidade_movimentacoes: number
          produtos_fonte: string[]
          medicoes_fonte: string[]
          metodo_media: string
          created_at?: string
        }
        Update: {
          id?: string
          cacl_id?: string
          terminal_id?: string
          tanque_id?: string
          produto_id?: string
          data?: string
          periodo_inicio?: string
          periodo_fim?: string
          temperatura_media?: number
          coeficiente?: number
          fator_correcao?: number
          total_ambiente?: number
          total_20_anterior?: number
          total_20_oficial?: number
          quantidade_movimentacoes?: number
          produtos_fonte?: string[]
          medicoes_fonte?: string[]
          metodo_media?: string
          created_at?: string
        }
        Relationships: []
      }
      ordens_analises: {
        Row: {
          id: string
          numero_controle: number | null
          data_criacao: string
          tipo_analise: string
          status: string
          terminal_id: string | null
          movimentacao_id: string | null
          ordem_id: string | null
          usuario_id: string | null
          produto_id: string | null
          produto_nome: string | null
          transportadora: string | null
          motorista: string | null
          notas_fiscais: string | null
          placa_cavalo: string | null
          carreta1: string | null
          carreta2: string | null
          temperatura_amostra: number | null
          densidade_observada: number | null
          temperatura_ct: number | null
          densidade_20c: number | null
          fator_correcao: number | null
          n_compartimento: number | null
          capacidade_aferida: number | null
          valor_seta: number | null
          acao_seta: string | null
          origem_ambiente: number | null
          destino_ambiente: number | null
          origem_20c: number | null
          destino_20c: number | null
          analise_concluida: boolean
          data_analise: string | null
          hora_analise: string | null
          tipo_operacao: string | null
          tanque_id: string | null
          cancelada_em: string | null
          cancelada_por: string | null
          motivo_cancelamento: string | null
          medicao_laboratorio_id: string | null
          componentes_estoque: Json
          modo_estoque_composto: string | null
          recebimento_rodas: { movimentacao_id: string, compartimento: number, placa: string, volume_amb: number, volume_20?: number, nota_fiscal?: string }[]
          recebimento_efetivo: string | null
          created_at: string
        }
        Insert: {
          id?: string
          numero_controle?: number | null
          data_criacao?: string
          tipo_analise?: string
          status?: string
          terminal_id?: string | null
          movimentacao_id?: string | null
          ordem_id?: string | null
          usuario_id?: string | null
          produto_id?: string | null
          produto_nome?: string | null
          transportadora?: string | null
          motorista?: string | null
          notas_fiscais?: string | null
          placa_cavalo?: string | null
          carreta1?: string | null
          carreta2?: string | null
          temperatura_amostra?: number | null
          densidade_observada?: number | null
          temperatura_ct?: number | null
          densidade_20c?: number | null
          fator_correcao?: number | null
          n_compartimento?: number | null
          capacidade_aferida?: number | null
          valor_seta?: number | null
          acao_seta?: string | null
          origem_ambiente?: number | null
          destino_ambiente?: number | null
          origem_20c?: number | null
          destino_20c?: number | null
          analise_concluida?: boolean
          data_analise?: string | null
          hora_analise?: string | null
          tipo_operacao?: string | null
          tanque_id?: string | null
          cancelada_em?: string | null
          cancelada_por?: string | null
          motivo_cancelamento?: string | null
          medicao_laboratorio_id?: string | null
          componentes_estoque?: Json
          modo_estoque_composto?: string | null
          recebimento_rodas?: Json
          recebimento_efetivo?: string | null
          created_at?: string
        }
        Update: {
          id?: string
          numero_controle?: number | null
          data_criacao?: string
          tipo_analise?: string
          status?: string
          terminal_id?: string | null
          movimentacao_id?: string | null
          ordem_id?: string | null
          usuario_id?: string | null
          produto_id?: string | null
          produto_nome?: string | null
          transportadora?: string | null
          motorista?: string | null
          notas_fiscais?: string | null
          placa_cavalo?: string | null
          carreta1?: string | null
          carreta2?: string | null
          temperatura_amostra?: number | null
          densidade_observada?: number | null
          temperatura_ct?: number | null
          densidade_20c?: number | null
          fator_correcao?: number | null
          n_compartimento?: number | null
          capacidade_aferida?: number | null
          valor_seta?: number | null
          acao_seta?: string | null
          origem_ambiente?: number | null
          destino_ambiente?: number | null
          origem_20c?: number | null
          destino_20c?: number | null
          analise_concluida?: boolean
          data_analise?: string | null
          hora_analise?: string | null
          tipo_operacao?: string | null
          tanque_id?: string | null
          cancelada_em?: string | null
          cancelada_por?: string | null
          motivo_cancelamento?: string | null
          medicao_laboratorio_id?: string | null
          componentes_estoque?: Json
          modo_estoque_composto?: string | null
          recebimento_rodas?: Json
          recebimento_efetivo?: string | null
          created_at?: string
        }
        Relationships: []
      }
      bombeios: {
        Row: {
          id: string
          num_controle: number | null
          data: string
          horario: string | null
          terminal_id: string | null
          empresa_id: string | null
          tanque_id: string | null
          tanque_id_2: string | null
          medicao_inicial_id: string | null
          medicao_final_id: string | null
          volumes_solicitados: Record<string, number>
          quantidades_faturadas: Record<string, number>
          total_bombeio: number | null
          qtd_total_faturada: number | null
          rateio: boolean
          observacoes: string | null
          created_by: string | null
          created_at: string
          updated_at: string
        }
        Insert: {
          id?: string
          num_controle?: number | null
          data?: string
          horario?: string | null
          terminal_id?: string | null
          empresa_id?: string | null
          tanque_id?: string | null
          tanque_id_2?: string | null
          medicao_inicial_id?: string | null
          medicao_final_id?: string | null
          volumes_solicitados?: Record<string, number>
          quantidades_faturadas?: Record<string, number>
          total_bombeio?: number | null
          qtd_total_faturada?: number | null
          rateio?: boolean
          observacoes?: string | null
          created_by?: string | null
          created_at?: string
          updated_at?: string
        }
        Update: {
          id?: string
          num_controle?: number | null
          data?: string
          horario?: string | null
          terminal_id?: string | null
          empresa_id?: string | null
          tanque_id?: string | null
          tanque_id_2?: string | null
          medicao_inicial_id?: string | null
          medicao_final_id?: string | null
          volumes_solicitados?: Record<string, number>
          quantidades_faturadas?: Record<string, number>
          total_bombeio?: number | null
          qtd_total_faturada?: number | null
          rateio?: boolean
          observacoes?: string | null
          created_by?: string | null
          created_at?: string
          updated_at?: string
        }
        Relationships: []
      }
      medicoes: {
        Row: {
          id: string
          num_controle: number | null
          data: string
          data_referencia: string | null
          finalidade: string | null
          horario: string | null
          produto_id: string | null
          tanque_id: string | null
          terminal_id: string | null
          usuario_id: string | null
          bombeio_id: string | null
          altura_total_cm: number | null
          volume_total_liquido: number | null
          vol_agua: number | null
          temperatura_tanque: number | null
          densidade_observada: number | null
          temperatura_amostra: number | null
          densidade_20: number | null
          fcv: number | null
          massa: number | null
          volume_20: number | null
          volume_ambiente: number | null
          observacoes: string | null
          created_at: string
        }
        Insert: {
          id?: string
          num_controle?: number | null
          data?: string
          data_referencia?: string | null
          finalidade?: string | null
          horario?: string | null
          produto_id?: string | null
          tanque_id?: string | null
          terminal_id?: string | null
          usuario_id?: string | null
          bombeio_id?: string | null
          altura_total_cm?: number | null
          volume_total_liquido?: number | null
          vol_agua?: number | null
          temperatura_tanque?: number | null
          densidade_observada?: number | null
          temperatura_amostra?: number | null
          densidade_20?: number | null
          fcv?: number | null
          massa?: number | null
          volume_20?: number | null
          volume_ambiente?: number | null
          observacoes?: string | null
          created_at?: string
        }
        Update: {
          id?: string
          num_controle?: number | null
          data?: string
          data_referencia?: string | null
          finalidade?: string | null
          horario?: string | null
          produto_id?: string | null
          tanque_id?: string | null
          terminal_id?: string | null
          usuario_id?: string | null
          bombeio_id?: string | null
          altura_total_cm?: number | null
          volume_total_liquido?: number | null
          vol_agua?: number | null
          temperatura_tanque?: number | null
          densidade_observada?: number | null
          temperatura_amostra?: number | null
          densidade_20?: number | null
          fcv?: number | null
          massa?: number | null
          volume_20?: number | null
          volume_ambiente?: number | null
          observacoes?: string | null
          created_at?: string
        }
        Relationships: []
      }
      contratos: {
        Row: {
          id: string
          tipo: string
          numero: string | null
          empresa_id: string | null
          produto_id: string | null
          terminal_id: string | null
          vigencia_inicio: string | null
          vigencia_fim: string | null
          volume: number | null
          preco: number | null
          status: string
          observacao: string | null
          created_by: string | null
          created_at: string
          updated_at: string
        }
        Insert: {
          id?: string
          tipo: string
          numero?: string | null
          empresa_id?: string | null
          produto_id?: string | null
          terminal_id?: string | null
          vigencia_inicio?: string | null
          vigencia_fim?: string | null
          volume?: number | null
          preco?: number | null
          status?: string
          observacao?: string | null
          created_by?: string | null
          created_at?: string
          updated_at?: string
        }
        Update: {
          id?: string
          tipo?: string
          numero?: string | null
          empresa_id?: string | null
          produto_id?: string | null
          terminal_id?: string | null
          vigencia_inicio?: string | null
          vigencia_fim?: string | null
          volume?: number | null
          preco?: number | null
          status?: string
          observacao?: string | null
          created_by?: string | null
          created_at?: string
          updated_at?: string
        }
        Relationships: []
      }
      tabela_precos_refinaria: {
        Row: {
          id: string
          terminal_id: string | null
          produto_id: string | null
          vigencia_inicio: string
          vigencia_fim: string | null
          preco: number
          ativo: boolean
          observacao: string | null
          created_at: string
        }
        Insert: {
          id?: string
          terminal_id?: string | null
          produto_id?: string | null
          vigencia_inicio?: string
          vigencia_fim?: string | null
          preco: number
          ativo?: boolean
          observacao?: string | null
          created_at?: string
        }
        Update: {
          id?: string
          terminal_id?: string | null
          produto_id?: string | null
          vigencia_inicio?: string
          vigencia_fim?: string | null
          preco?: number
          ativo?: boolean
          observacao?: string | null
          created_at?: string
        }
        Relationships: []
      }
      conta_corrente_lancamentos: {
        Row: {
          id: string
          data: string
          terminal_id: string | null
          produto_id: string | null
          empresa_id: string | null
          nf: string | null
          forma_pag: string | null
          qtd: number | null
          entrada: number | null
          preco: number | null
          preco_tabela: number | null
          total_nf: number | null
          dif_preco: number | null
          observacao: string | null
          created_by: string | null
          created_at: string
        }
        Insert: {
          id?: string
          data?: string
          terminal_id?: string | null
          produto_id?: string | null
          empresa_id?: string | null
          nf?: string | null
          forma_pag?: string | null
          qtd?: number | null
          entrada?: number | null
          preco?: number | null
          preco_tabela?: number | null
          total_nf?: number | null
          dif_preco?: number | null
          observacao?: string | null
          created_by?: string | null
          created_at?: string
        }
        Update: {
          id?: string
          data?: string
          terminal_id?: string | null
          produto_id?: string | null
          empresa_id?: string | null
          nf?: string | null
          forma_pag?: string | null
          qtd?: number | null
          entrada?: number | null
          preco?: number | null
          preco_tabela?: number | null
          total_nf?: number | null
          dif_preco?: number | null
          observacao?: string | null
          created_by?: string | null
          created_at?: string
        }
        Relationships: []
      }
      analises_conformidade: {
        Row: {
          id: string
          data_analise: string
          terminal_id: string | null
          produto_id: string | null
          placa: string | null
          amostra_ref: string | null
          temperatura: number | null
          densidade: number | null
          resultado: string
          observacao: string | null
          usuario_id: string | null
          created_at: string
        }
        Insert: {
          id?: string
          data_analise?: string
          terminal_id?: string | null
          produto_id?: string | null
          placa?: string | null
          amostra_ref?: string | null
          temperatura?: number | null
          densidade?: number | null
          resultado?: string
          observacao?: string | null
          usuario_id?: string | null
          created_at?: string
        }
        Update: {
          id?: string
          data_analise?: string
          terminal_id?: string | null
          produto_id?: string | null
          placa?: string | null
          amostra_ref?: string | null
          temperatura?: number | null
          densidade?: number | null
          resultado?: string
          observacao?: string | null
          usuario_id?: string | null
          created_at?: string
        }
        Relationships: []
      }
      processos_juridicos: {
        Row: { id: string, numero: string | null, tipo: string, parte: string | null, terminal_id: string | null, status: string, prazo: string | null, responsavel: string | null, observacao: string | null, created_by: string | null, created_at: string, updated_at: string }
        Insert: { id?: string, numero?: string | null, tipo?: string, parte?: string | null, terminal_id?: string | null, status?: string, prazo?: string | null, responsavel?: string | null, observacao?: string | null, created_by?: string | null, created_at?: string, updated_at?: string }
        Update: { id?: string, numero?: string | null, tipo?: string, parte?: string | null, terminal_id?: string | null, status?: string, prazo?: string | null, responsavel?: string | null, observacao?: string | null, created_by?: string | null, created_at?: string, updated_at?: string }
        Relationships: []
      }
      docs_juridicos: {
        Row: { id: string, titulo: string, categoria: string, processo_id: string | null, vigencia_fim: string | null, arquivo_url: string | null, observacao: string | null, created_by: string | null, created_at: string }
        Insert: { id?: string, titulo: string, categoria?: string, processo_id?: string | null, vigencia_fim?: string | null, arquivo_url?: string | null, observacao?: string | null, created_by?: string | null, created_at?: string }
        Update: { id?: string, titulo?: string, categoria?: string, processo_id?: string | null, vigencia_fim?: string | null, arquivo_url?: string | null, observacao?: string | null, created_by?: string | null, created_at?: string }
        Relationships: []
      }
      colaboradores: {
        Row: { id: string, nome: string, cpf: string | null, cargo: string | null, terminal_id: string | null, status: string, admissao: string | null, email: string | null, telefone: string | null, created_at: string, updated_at: string }
        Insert: { id?: string, nome: string, cpf?: string | null, cargo?: string | null, terminal_id?: string | null, status?: string, admissao?: string | null, email?: string | null, telefone?: string | null, created_at?: string, updated_at?: string }
        Update: { id?: string, nome?: string, cpf?: string | null, cargo?: string | null, terminal_id?: string | null, status?: string, admissao?: string | null, email?: string | null, telefone?: string | null, created_at?: string, updated_at?: string }
        Relationships: []
      }
      treinamentos_rh: {
        Row: { id: string, colaborador_id: string, tipo: string, data_realizacao: string | null, validade: string | null, comprovante_url: string | null, observacao: string | null, created_at: string }
        Insert: { id?: string, colaborador_id: string, tipo?: string, data_realizacao?: string | null, validade?: string | null, comprovante_url?: string | null, observacao?: string | null, created_at?: string }
        Update: { id?: string, colaborador_id?: string, tipo?: string, data_realizacao?: string | null, validade?: string | null, comprovante_url?: string | null, observacao?: string | null, created_at?: string }
        Relationships: []
      }
      ativos: {
        Row: { id: string, tag: string, tipo: string, descricao: string | null, terminal_id: string | null, status: string, created_at: string, updated_at: string }
        Insert: { id?: string, tag: string, tipo?: string, descricao?: string | null, terminal_id?: string | null, status?: string, created_at?: string, updated_at?: string }
        Update: { id?: string, tag?: string, tipo?: string, descricao?: string | null, terminal_id?: string | null, status?: string, created_at?: string, updated_at?: string }
        Relationships: []
      }
      os_manutencao: {
        Row: { id: string, numero: string | null, ativo_id: string | null, prioridade: string, status: string, descricao: string, previsao: string | null, conclusao: string | null, responsavel: string | null, created_by: string | null, created_at: string, updated_at: string }
        Insert: { id?: string, numero?: string | null, ativo_id?: string | null, prioridade?: string, status?: string, descricao: string, previsao?: string | null, conclusao?: string | null, responsavel?: string | null, created_by?: string | null, created_at?: string, updated_at?: string }
        Update: { id?: string, numero?: string | null, ativo_id?: string | null, prioridade?: string, status?: string, descricao?: string, previsao?: string | null, conclusao?: string | null, responsavel?: string | null, created_by?: string | null, created_at?: string, updated_at?: string }
        Relationships: []
      }
      checklists_compliance: {
        Row: { id: string, tipo: string, titulo: string, terminal_id: string | null, data: string, resultado: string, itens: unknown, observacao: string | null, created_by: string | null, created_at: string }
        Insert: { id?: string, tipo?: string, titulo: string, terminal_id?: string | null, data?: string, resultado?: string, itens?: unknown, observacao?: string | null, created_by?: string | null, created_at?: string }
        Update: { id?: string, tipo?: string, titulo?: string, terminal_id?: string | null, data?: string, resultado?: string, itens?: unknown, observacao?: string | null, created_by?: string | null, created_at?: string }
        Relationships: []
      }
      nao_conformidades: {
        Row: { id: string, origem: string | null, titulo: string, severidade: string, status: string, prazo: string | null, acao_corretiva: string | null, terminal_id: string | null, checklist_id: string | null, created_by: string | null, created_at: string, updated_at: string }
        Insert: { id?: string, origem?: string | null, titulo: string, severidade?: string, status?: string, prazo?: string | null, acao_corretiva?: string | null, terminal_id?: string | null, checklist_id?: string | null, created_by?: string | null, created_at?: string, updated_at?: string }
        Update: { id?: string, origem?: string | null, titulo?: string, severidade?: string, status?: string, prazo?: string | null, acao_corretiva?: string | null, terminal_id?: string | null, checklist_id?: string | null, created_by?: string | null, created_at?: string, updated_at?: string }
        Relationships: []
      }
      tcv_alcool: {
        Row: { id: string, temp_obs: number, densid_obs: number | null, fcv: number, densid_vinte: number, grau_alcol_gl: number | null }
        Insert: { id?: string, temp_obs: number, densid_obs?: number | null, fcv: number, densid_vinte: number, grau_alcol_gl?: number | null }
        Update: { id?: string, temp_obs?: number, densid_obs?: number | null, fcv?: number, densid_vinte?: number, grau_alcol_gl?: number | null }
        Relationships: []
      }
      tcd_alcool: {
        Row: { id: string, temperatura_obs: number, densid_obs: number, densid_vinte: number }
        Insert: { id?: string, temperatura_obs: number, densid_obs: number, densid_vinte: number }
        Update: { id?: string, temperatura_obs?: number, densid_obs?: number, densid_vinte?: number }
        Relationships: []
      }
      tcd_petroleo: {
        Row: { id: string, temperatura_obs: number, densid_obs: number, densid_vinte: number }
        Insert: { id?: string, temperatura_obs: number, densid_obs: number, densid_vinte: number }
        Update: { id?: string, temperatura_obs?: number, densid_obs?: number, densid_vinte?: number }
        Relationships: []
      }
      tcv_petroleo: {
        Row: { id: string, temperatura_obs: number, densid_vinte: number, fcv: number }
        Insert: { id?: string, temperatura_obs: number, densid_vinte: number, fcv: number }
        Update: { id?: string, temperatura_obs?: number, densid_vinte?: number, fcv?: number }
        Relationships: []
      }
    }
    Views: {
      vw_sobras_perdas_eventos: {
        Row: {
          tipo_resultado: string
          evento_id: string
          movimentacao_id: string | null
          ordem_id: string | null
          analise_id: string | null
          cacl_id: string | null
          data_operacional: string
          terminal_id: string | null
          terminal_nome: string | null
          empresa_id: string | null
          empresa_nome: string | null
          produto_id: string | null
          produto_nome: string | null
          tanque_id: string | null
          tanque_referencia: string | null
          referencia: string
          resultado_litros: number | null
          movimentacao_base_litros: number | null
          percentual: number | null
          status: string
          detalhes: Json
        }
        Relationships: []
      }
    }
    Functions: {
      validar_tanque_telemetria: { Args: { p_coletor: string, p_numero: number, p_tanque: string, p_validado: boolean }, Returns: undefined }
      historico_tanque_telemetria: { Args: { p_coletor: string, p_numero: number, p_horas: number }, Returns: PontoTelemetria[] }
      consultar_sobre_rodas: { Args: { p_terminal: string, p_ate?: string }, Returns: Json }
      descarregar_sobre_rodas: { Args: { p_id: string, p_lote: string, p_tanque: string, p_data: string, p_volume_amb: number, p_volume_20: number, p_observacoes: string }, Returns: string }
      listar_produtos_operacao: { Args: { p_terminal_id: string, p_tipo: string }, Returns: Database['public']['Tables']['produtos']['Row'][] }
      buscar_clientes: { Args: { p_busca: string }, Returns: Cliente[] }
      salvar_pedido_venda: {
        Args: { p_dados: Json, p_id?: string, p_revisao?: number }
        Returns: string
      }
      salvar_bases_usuario: {
        Args: {
          p_usuario_id: string
          p_terminal_ids: string[]
          p_terminal_principal_id: string | null
        }
        Returns: undefined
      }
      saldo_aditivo: {
        Args: { p_terminal_id: string, p_insumo_id: string }
        Returns: number
      }
      registrar_entrada_aditivo: {
        Args: {
          p_terminal_id: string
          p_insumo_id: string
          p_empresa_id: string | null
          p_quantidade_l: number
          p_observacoes: string | null
        }
        Returns: undefined
      }
      consultar_sobras_perdas: {
        Args: {
          p_data_inicial: string
          p_data_final: string
          p_terminal_ids?: string[] | null
          p_produto_ids?: string[] | null
          p_tanque_ids?: string[] | null
          p_tipos?: string[] | null
          p_status?: string[] | null
        }
        Returns: {
          tipo_resultado: string
          evento_id: string
          movimentacao_id: string | null
          ordem_id: string | null
          analise_id: string | null
          cacl_id: string | null
          data_operacional: string
          terminal_id: string | null
          terminal_nome: string | null
          empresa_id: string | null
          empresa_nome: string | null
          produto_id: string | null
          produto_nome: string | null
          tanque_id: string | null
          tanque_referencia: string | null
          referencia: string
          resultado_litros: number | null
          movimentacao_base_litros: number | null
          percentual: number | null
          status: string
          detalhes: Json
        }[]
      }
      criar_ordens_por_produto: {
        Args: { p_ordem: Json, p_compartimentos: Json }
        Returns: {
          ordem_id: string
          n_controle: number
          produto_id: string
          movimentacao_id: string
        }[]
      }
      criar_ordens_por_alocacao: {
        Args: { p_ordem: Json, p_compartimentos: Json }
        Returns: {
          ordem_id: string
          n_controle: number
          produto_id: string
          movimentacao_id: string
        }[]
      }
      criar_ordens_e_cadastrar_frota: {
        Args: { p_ordem: Json, p_compartimentos: Json, p_frota: Json }
        Returns: {
          ordem_id: string
          n_controle: number
          produto_id: string
          movimentacao_id: string
        }[]
      }
      programar_vendas_com_frota: {
        Args: { p_ordem: Json, p_compartimentos: Json, p_frota: Json }
        Returns: {
          ordem_id: string
          n_controle: number
          produto_id: string
          movimentacao_id: string
        }[]
      }
      criar_vendas_programadas_com_aditivacao: {
        Args: { p_ordem: Json, p_compartimentos: Json }
        Returns: {
          ordem_id: string
          n_controle: number
          produto_id: string
          movimentacao_id: string
        }[]
      }
      salvar_composicao_produto: {
        Args: {
          p_produto_id: string
          p_composicao_id: string | null
          p_vigencia_inicio: string
          p_vigencia_fim: string | null
          p_ativo: boolean
          p_itens: Json
        }
        Returns: string | null
      }
      current_user_nivel: {
        Args: Record<string, never>
        Returns: number
      }
      is_admin: {
        Args: Record<string, never>
        Returns: boolean
      }
      fn_estoque_inicial_tanque: {
        Args: {
          p_tanque_id: string
          p_data: string
          p_terminal_id?: string
          p_produto_id?: string
        }
        Returns: number
      }
      saldo_inicial_estoque_tanques_geral: {
        Args: {
          p_tanque_id: string
          p_data: string
        }
        Returns: number
      }
      estoque_geral: {
        Args: {
          p_terminal_id: string
          p_data: string
          p_produto_id?: string
          p_empresa_id?: string
        }
        Returns: unknown
      }
      estoque_geral_periodo: {
        Args: {
          p_terminal_id: string
          p_data_ini: string
          p_data_fim: string
          p_produto_id?: string
        }
        Returns: {
          produto_id: string
          produto_nome: string
          estoque_inicial: number
          entradas: number
          saidas: number
          estoque_final: number
          capacidade: number
        }[]
      }
      lookup_tcv_alcool: {
        Args: { p_temp: number, p_dens20: number }
        Returns: { fcv: number, densid_vinte: number, grau_alcol_gl: number | null, fonte: string }[]
      }
      calcular_correcao_alcool_nbr5992: {
        Args: { p_temp_amostra: number, p_dens: number, p_temp_ct: number }
        Returns: {
          densid_vinte: number
          densid_ct: number
          fcv: number
          grau_alcool_inpm: number
          grau_alcool_gl: number
          fonte: string
        }[]
      }
      lookup_tcd_alcool: {
        Args: { p_temp: number, p_dens: number }
        Returns: { densid_vinte: number, fonte: string }[]
      }
      lookup_tcd_petroleo: {
        Args: { p_temp: number, p_dens: number }
        Returns: { densid_vinte: number, fonte: string }[]
      }
      lookup_tcv_petroleo: {
        Args: { p_temp: number, p_dens20: number }
        Returns: { fcv: number, fonte: string }[]
      }
      lookup_tcv_petroleo_detalhe: {
        Args: { p_temp: number, p_dens20: number }
        Returns: { fcv: number, densid_vinte: number, fonte: string }[]
      }
      emitir_cacl_reconciliado: {
        Args: { p_cacl_id: string }
        Returns: {
          ajuste_ambiente: number
          ajuste_vinte: number
          estoque_esperado_ambiente: number
          estoque_esperado_vinte: number
        }[]
      }
      cancelar_cacl_reconciliado: {
        Args: { p_cacl_id: string }
        Returns: undefined
      }
      calcular_fcv_cacl: {
        Args: { p_produto_id: string, p_temperatura_tanque: number }
        Returns: { fcv: number, coeficiente: number }[]
      }
      calcular_correcao_cacl: {
        Args: { p_produto_id: string, p_temp_amostra: number, p_dens_obs: number, p_temp_tanque: number }
        Returns: { dens20: number, fcv: number, coeficiente: number | null, fonte: string }[]
      }
      reconciliar_saidas_diarias_oficiais: {
        Args: { p_cacl_id: string }
        Returns: number
      }
      atualizar_volume_fiscal_20: {
        Args: { p_movimentacao_id: string, p_volume_20: number }
        Returns: undefined
      }
      cancelar_certificado: {
        Args: { p_analise_id: string, p_motivo: string }
        Returns: undefined
      }
      buscar_medicao_laboratorio: {
        Args: {
          p_ordem_id: string
          p_movimentacao_id: string
          p_tipo_analise: string
          p_momento?: string
        }
        Returns: Database['public']['Tables']['temp_e_dens']['Row'][]
      }
      cancelar_medicao_laboratorio: {
        Args: { p_medicao_id: string, p_motivo: string }
        Returns: undefined
      }
      sincronizar_movimentacoes_bombeio: {
        Args: { p_bombeio_id: string, p_cotas: Json, p_volume_total: number | null }
        Returns: undefined
      }
      atualizar_status_ordem_circuito: {
        Args: { p_ordem_id: string, p_novo_status: string }
        Returns: string
      }
      atualizar_status_ordens_circuito: {
        Args: { p_ordem_ids: string[], p_acao?: string }
        Returns: number
      }
      salvar_tabela_arqueacao: {
        Args: {
          p_tabela_id: string | null
          p_tanque_id: string
          p_codigo_certificado: string | null
          p_data_emissao: string | null
          p_data_validade: string | null
          p_unidade_origem: string
          p_permite_interpolacao: boolean
          p_modo_interpolacao: string
          p_ativa: boolean
          p_observacoes: string | null
          p_pontos: Json
        }
        Returns: string
      }
      consultar_volume_arqueacao: {
        Args: { p_tanque_id: string, p_altura_mm: number }
        Returns: {
          tabela_id: string
          versao: number
          altura_inferior_mm: number
          altura_superior_mm: number
          volume_l: number
          exato: boolean
          interpolado: boolean
        }[]
      }
    }
    Enums: Record<string, never>
    CompositeTypes: Record<string, never>
  }
}
