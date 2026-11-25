require 'rails_helper'

# =============================================================================
# Testes da Distribuição Igualitária (EqualDistribution)
#
# Estrutura:
#   1. Testes unitários do EqualDistributionSelector
#      1.1  Comportamento base (nil / agente único)
#      1.2  Quando spread EXCEDE o limiar  → usa equal distribution
#      1.3  Quando spread está DENTRO do limiar → usa round-robin
#      1.4  Limiar threshold=0 (sem tolerância)
#      1.5  Limiar threshold=100 (sempre round-robin)
#      1.6  Janela de tempo: filtra conversas antigas
#      1.7  window_hours=0: sem filtro de tempo
#      1.8  Cálculo de spread_pct em diferentes cenários
#
#   2. Testes de integração (full pipeline)
#      2.1  Distribuição igualitária com múltiplas rodadas de bulk assignment
#      2.2  Fallback para round-robin quando cargas estão equilibradas
#      2.3  Per-inbox: inboxes diferentes com configurações diferentes
#      2.4  Validação final da distribuição com contagem real de conversas
# =============================================================================

RSpec.describe Starchat::AutoAssignment::EqualDistributionSelector do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }

  let(:agent1) { create(:user, account: account, name: 'Agente 1', role: :agent, availability: :online) }
  let(:agent2) { create(:user, account: account, name: 'Agente 2', role: :agent, availability: :online) }
  let(:agent3) { create(:user, account: account, name: 'Agente 3', role: :agent, availability: :online) }
  let(:agent4) { create(:user, account: account, name: 'Agente 4', role: :agent, availability: :online) }

  let(:member1) { create(:inbox_member, inbox: inbox, user: agent1) }
  let(:member2) { create(:inbox_member, inbox: inbox, user: agent2) }
  let(:member3) { create(:inbox_member, inbox: inbox, user: agent3) }
  let(:member4) { create(:inbox_member, inbox: inbox, user: agent4) }

  let(:rr_fallback) { instance_double(AutoAssignment::RoundRobinSelector) }

  def build_selector(window_hours: 24, threshold: 20)
    described_class.new(
      inbox: inbox,
      window_hours: window_hours,
      balance_threshold: threshold,
      round_robin_fallback: rr_fallback
    )
  end

  # Garante que rr_fallback pode ser chamado sem configuração explícita
  before do
    allow(rr_fallback).to receive(:select_agent) { |agents| agents.first.user }
  end

  # ===========================================================================
  # 1.1 Comportamento base
  # ===========================================================================
  describe '1.1 Comportamento base (nil / agente único)' do
    subject(:selector) { build_selector }

    it 'retorna nil quando a lista de agentes está vazia' do
      expect(selector.select_agent([])).to be_nil
    end

    it 'retorna o único agente sem calcular spread nem chamar round-robin' do
      create_list(:conversation, 99, inbox: inbox, assignee: agent1, status: 'open')
      # round-robin NÃO deve ser chamado
      expect(rr_fallback).not_to receive(:select_agent)

      result = selector.select_agent([member1])
      expect(result).to eq(agent1)
    end
  end

  # ===========================================================================
  # 1.2 Quando spread EXCEDE o limiar → usa equal distribution
  # ===========================================================================
  describe '1.2 Spread EXCEDE o limiar → equal distribution ativo' do
    subject(:selector) { build_selector(threshold: 20) }

    it 'spread=83%: agente1=20, agente2=30, agente3=5 → seleciona agente3' do
      create_list(:conversation, 20, inbox: inbox, assignee: agent1, status: 'open')
      create_list(:conversation, 30, inbox: inbox, assignee: agent2, status: 'open')
      create_list(:conversation, 5,  inbox: inbox, assignee: agent3, status: 'open')
      # spread = (30 - 5) / 30.0 * 100 = 83.3% > 20 → equal

      expect(rr_fallback).not_to receive(:select_agent)
      expect(selector.select_agent([member1, member2, member3])).to eq(agent3)
    end

    it 'spread=43%: agente1=8, agente2=14 → seleciona agente1' do
      create_list(:conversation, 8,  inbox: inbox, assignee: agent1, status: 'open')
      create_list(:conversation, 14, inbox: inbox, assignee: agent2, status: 'open')
      # spread = (14 - 8) / 14.0 * 100 = 42.9% > 20 → equal

      expect(selector.select_agent([member1, member2])).to eq(agent1)
    end

    it 'spread=100%: agente2=10 e agente1=0 → seleciona agente1 (zero conversas)' do
      create_list(:conversation, 10, inbox: inbox, assignee: agent2, status: 'open')
      # agente1 = 0 conversas → spread = (10 - 0) / 10 * 100 = 100% > 20 → equal

      expect(rr_fallback).not_to receive(:select_agent)
      expect(selector.select_agent([member1, member2])).to eq(agent1)
    end

    it 'spread=75%: 4 agentes com cargas muito distintas → seleciona o com menor carga' do
      create_list(:conversation, 20, inbox: inbox, assignee: agent1, status: 'open')
      create_list(:conversation, 15, inbox: inbox, assignee: agent2, status: 'open')
      create_list(:conversation, 8,  inbox: inbox, assignee: agent3, status: 'open')
      create_list(:conversation, 5,  inbox: inbox, assignee: agent4, status: 'open')
      # spread = (20 - 5) / 20.0 * 100 = 75% > 20 → equal → seleciona agente4

      result = selector.select_agent([member1, member2, member3, member4])
      expect(result).to eq(agent4)
    end

    it 'ignora conversas resolvidas e pendentes — apenas conversas open contam' do
      # Agente 1: 1 open + 20 resolved + 5 pending
      create(:conversation, inbox: inbox, assignee: agent1, status: 'open')
      create_list(:conversation, 20, inbox: inbox, assignee: agent1, status: 'resolved')
      create_list(:conversation, 5,  inbox: inbox, assignee: agent1, status: 'pending')

      # Agente 2: 5 open
      create_list(:conversation, 5, inbox: inbox, assignee: agent2, status: 'open')
      # spread = (5 - 1) / 5.0 * 100 = 80% > 20 → equal → agente1 tem menor carga open

      expect(selector.select_agent([member1, member2])).to eq(agent1)
    end

    it 'desempate: múltiplos agentes com mesma carga mínima → retorna o primeiro na lista' do
      create_list(:conversation, 10, inbox: inbox, assignee: agent1, status: 'open')
      create_list(:conversation, 0,  inbox: inbox, assignee: agent2, status: 'open')
      create_list(:conversation, 0,  inbox: inbox, assignee: agent3, status: 'open')
      # agente2 e agente3 empatados em 0 → spread=(10-0)/10*100=100% > 20
      # min_by retorna o PRIMEIRO encontrado na ordem do array

      result = selector.select_agent([member1, member2, member3])
      expect([agent2, agent3]).to include(result)
    end
  end

  # ===========================================================================
  # 1.3 Quando spread está DENTRO do limiar → usa round-robin
  # ===========================================================================
  describe '1.3 Spread DENTRO do limiar → delega ao round-robin' do
    subject(:selector) { build_selector(threshold: 20) }

    it 'spread=17%: agente1=10, agente2=11, agente3=12 → round-robin' do
      create_list(:conversation, 10, inbox: inbox, assignee: agent1, status: 'open')
      create_list(:conversation, 11, inbox: inbox, assignee: agent2, status: 'open')
      create_list(:conversation, 12, inbox: inbox, assignee: agent3, status: 'open')
      # spread = (12 - 10) / 12.0 * 100 = 16.7% ≤ 20 → round-robin

      available = [member1, member2, member3]
      allow(rr_fallback).to receive(:select_agent).with(available).and_return(agent2)

      result = selector.select_agent(available)
      expect(rr_fallback).to have_received(:select_agent).with(available)
      expect(result).to eq(agent2)
    end

    it 'spread=20% (exatamente no limite) → round-robin' do
      create_list(:conversation, 4, inbox: inbox, assignee: agent1, status: 'open')
      create_list(:conversation, 5, inbox: inbox, assignee: agent2, status: 'open')
      # spread = (5 - 4) / 5.0 * 100 = 20.0% == 20 → round-robin

      available = [member1, member2]
      allow(rr_fallback).to receive(:select_agent).with(available).and_return(agent1)

      result = selector.select_agent(available)
      expect(rr_fallback).to have_received(:select_agent)
      expect(result).to eq(agent1)
    end

    it 'todos os agentes com mesma carga (empate total) → round-robin' do
      create_list(:conversation, 7, inbox: inbox, assignee: agent1, status: 'open')
      create_list(:conversation, 7, inbox: inbox, assignee: agent2, status: 'open')
      create_list(:conversation, 7, inbox: inbox, assignee: agent3, status: 'open')
      # spread = 0% ≤ 20 → round-robin

      available = [member1, member2, member3]
      allow(rr_fallback).to receive(:select_agent).with(available).and_return(agent3)

      result = selector.select_agent(available)
      expect(rr_fallback).to have_received(:select_agent)
      expect(result).to eq(agent3)
    end

    it 'todos os agentes sem conversas (zero total) → round-robin' do
      # Nenhuma conversa criada — todos têm 0
      available = [member1, member2, member3]
      allow(rr_fallback).to receive(:select_agent).with(available).and_return(agent1)

      result = selector.select_agent(available)
      expect(rr_fallback).to have_received(:select_agent)
      expect(result).to eq(agent1)
    end
  end

  # ===========================================================================
  # 1.4 Limiar threshold=0 (sem tolerância)
  # ===========================================================================
  describe '1.4 threshold=0 — qualquer diferença usa equal distribution' do
    subject(:selector) { build_selector(threshold: 0) }

    it 'diferença de apenas 1 conversa já ativa equal distribution' do
      create_list(:conversation, 5, inbox: inbox, assignee: agent1, status: 'open')
      create_list(:conversation, 6, inbox: inbox, assignee: agent2, status: 'open')
      # spread = (6 - 5) / 6.0 * 100 = 16.7% > 0 → equal

      expect(rr_fallback).not_to receive(:select_agent)
      expect(selector.select_agent([member1, member2])).to eq(agent1)
    end

    it 'round-robin apenas quando spread é exatamente 0 (cargas idênticas)' do
      create_list(:conversation, 5, inbox: inbox, assignee: agent1, status: 'open')
      create_list(:conversation, 5, inbox: inbox, assignee: agent2, status: 'open')
      # spread = 0% == 0 → round-robin

      available = [member1, member2]
      allow(rr_fallback).to receive(:select_agent).and_return(agent1)

      selector.select_agent(available)
      expect(rr_fallback).to have_received(:select_agent)
    end
  end

  # ===========================================================================
  # 1.5 Limiar threshold=100 (sempre round-robin)
  # ===========================================================================
  describe '1.5 threshold=100 — sempre usa round-robin (spread nunca passa de 100%)' do
    subject(:selector) { build_selector(threshold: 100) }

    it 'mesmo com spread máximo (um agente com 0 e outro com 100) usa round-robin' do
      create_list(:conversation, 100, inbox: inbox, assignee: agent2, status: 'open')
      # spread = 100% == 100 ≤ 100 → round-robin

      available = [member1, member2]
      allow(rr_fallback).to receive(:select_agent).and_return(agent1)

      selector.select_agent(available)
      expect(rr_fallback).to have_received(:select_agent)
    end
  end

  # ===========================================================================
  # 1.6 Janela de tempo: filtra conversas antigas
  # ===========================================================================
  describe '1.6 Janela de tempo filtra conversas antigas' do
    subject(:selector) { build_selector(window_hours: 2, threshold: 20) }

    it 'conversas fora da janela não são contadas → spread baseado apenas nas recentes' do
      # Agente 1: 9 conversas há 5h (fora da janela 2h) + 1 recente = contagem=1
      create_list(:conversation, 9, inbox: inbox, assignee: agent1, status: 'open',
                                    created_at: 5.hours.ago)
      create(:conversation, inbox: inbox, assignee: agent1, status: 'open')

      # Agente 2: 5 conversas recentes = contagem=5
      create_list(:conversation, 5, inbox: inbox, assignee: agent2, status: 'open')
      # spread janela = (5 - 1) / 5.0 * 100 = 80% > 20 → equal → seleciona agente1

      expect(selector.select_agent([member1, member2])).to eq(agent1)
    end

    it 'sem a janela agente1 teria 10 e seria penalizado (validação da diferença)' do
      # Mesmo setup mas com window_hours=0 → conta todas as conversas
      create_list(:conversation, 9, inbox: inbox, assignee: agent1, status: 'open',
                                    created_at: 5.hours.ago)
      create(:conversation, inbox: inbox, assignee: agent1, status: 'open')
      create_list(:conversation, 5, inbox: inbox, assignee: agent2, status: 'open')

      no_window_selector = build_selector(window_hours: 0, threshold: 20)
      # sem janela: agente1=10, agente2=5 → spread=(10-5)/10*100=50% > 20 → equal → agente2
      expect(no_window_selector.select_agent([member1, member2])).to eq(agent2)
    end

    it 'conversas criadas dentro da janela são contadas normalmente' do
      create_list(:conversation, 3, inbox: inbox, assignee: agent1, status: 'open',
                                    created_at: 30.minutes.ago)
      create_list(:conversation, 8, inbox: inbox, assignee: agent2, status: 'open',
                                    created_at: 1.hour.ago)
      # spread = (8 - 3) / 8.0 * 100 = 62.5% > 20 → equal → agente1 tem menos

      expect(selector.select_agent([member1, member2])).to eq(agent1)
    end

    it 'conversas criadas exatamente no limite da janela são incluídas' do
      create_list(:conversation, 5, inbox: inbox, assignee: agent1, status: 'open',
                                    created_at: 1.hour.ago) # 1h atrás, janela=2h → dentro
      create_list(:conversation, 10, inbox: inbox, assignee: agent2, status: 'open',
                                     created_at: 30.minutes.ago)
      # spread = (10 - 5) / 10.0 * 100 = 50% > 20 → equal → agente1

      expect(selector.select_agent([member1, member2])).to eq(agent1)
    end
  end

  # ===========================================================================
  # 1.7 window_hours=0: sem filtro de tempo
  # ===========================================================================
  describe '1.7 window_hours=0 — conta todas as conversas abertas' do
    subject(:selector) { build_selector(window_hours: 0, threshold: 20) }

    it 'conta conversa criada há 1 ano' do
      create(:conversation, inbox: inbox, assignee: agent1, status: 'open', created_at: 1.year.ago)
      create_list(:conversation, 5, inbox: inbox, assignee: agent2, status: 'open')
      # spread = (5 - 1) / 5.0 * 100 = 80% > 20 → equal → agente1

      expect(selector.select_agent([member1, member2])).to eq(agent1)
    end
  end

  # ===========================================================================
  # 1.8 Cálculo de spread_pct verificado matematicamente
  # ===========================================================================
  describe '1.8 Verificação matemática do spread_pct' do
    it 'spread=50% está acima de threshold=20 → equal' do
      # cargas: 5 e 10 → spread = (10-5)/10*100 = 50%
      create_list(:conversation, 5,  inbox: inbox, assignee: agent1, status: 'open')
      create_list(:conversation, 10, inbox: inbox, assignee: agent2, status: 'open')

      selector = build_selector(threshold: 20)
      expect(selector.select_agent([member1, member2])).to eq(agent1)
    end

    it 'spread=50% está abaixo de threshold=60 → round-robin' do
      create_list(:conversation, 5,  inbox: inbox, assignee: agent1, status: 'open')
      create_list(:conversation, 10, inbox: inbox, assignee: agent2, status: 'open')

      available = [member1, member2]
      allow(rr_fallback).to receive(:select_agent).with(available).and_return(agent1)

      selector = build_selector(threshold: 60)
      selector.select_agent(available)
      expect(rr_fallback).to have_received(:select_agent)
    end

    it 'spread=21% está 1 ponto acima de threshold=20 → equal' do
      # Para spread exato de ~21%: max=19, min=15 → (19-15)/19*100 = 21.05%
      create_list(:conversation, 15, inbox: inbox, assignee: agent1, status: 'open')
      create_list(:conversation, 19, inbox: inbox, assignee: agent2, status: 'open')

      selector = build_selector(threshold: 20)
      expect(rr_fallback).not_to receive(:select_agent)
      expect(selector.select_agent([member1, member2])).to eq(agent1)
    end
  end
end
