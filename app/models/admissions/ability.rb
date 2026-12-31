# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

module Admissions::Ability
  ADMISSION_PROCESS_CONFIG = [
    Admissions::AdmissionProcess,
    Admissions::AdmissionProcessPhase,
  ]

  ADMISSION_FORM_CONFIG = [
    Admissions::FormTemplate, Admissions::FormField,
  ]

  ADMISSION_COMMITTEE = [
    Admissions::AdmissionCommitteeMember, Admissions::AdmissionCommittee,
  ]

  ADMISSION_PHASE = [
    Admissions::AdmissionPhase,
    Admissions::AdmissionPhaseCommittee,
    Admissions::FormCondition
  ]

  ADMISSION_FILLED_MODELS = [
    Admissions::FilledForm, Admissions::FilledFormField,
    Admissions::FilledFormFieldScholarity,
    Admissions::LetterRequest,
  ]

  ADMISSION_FORM_EVALUATION = [
    Admissions::AdmissionPhaseEvaluation, Admissions::AdmissionPhaseResult
  ]

  ADMISSION_APPLICATION = [
    Admissions::AdmissionApplication, Admissions::AdmissionPendency
  ] + ADMISSION_FILLED_MODELS + ADMISSION_FORM_EVALUATION

  ADMISSION_RANKING = [
    Admissions::RankingConfig,
    Admissions::RankingColumn,
    Admissions::RankingGroup,
    Admissions::RankingMachine,
    Admissions::RankingProcess,
    Admissions::AdmissionProcessRanking,
  ]

  ADMISSION_RANKING_RESULT = [
    Admissions::AdmissionRankingResult,
  ]

  ADMISSION_REPORT = [
    Admissions::AdmissionReportConfig,
    Admissions::AdmissionReportGroup,
    Admissions::AdmissionReportColumn,
  ]

  ADMISSION_MODELS = (
    ADMISSION_PROCESS_CONFIG +
    ADMISSION_FORM_CONFIG +
    ADMISSION_COMMITTEE +
    ADMISSION_PHASE +
    ADMISSION_APPLICATION +
    ADMISSION_RANKING +
    ADMISSION_RANKING_RESULT +
    ADMISSION_REPORT
  )

  def initialize_admissions(user, roles)
    alias_action :map_student_form, :map_student_form_create_update, to: :map_student
    alias_action :custom_report_generate, :reset_report, to: :custom_report
    if roles[:manager]
      can :undo_consolidation, Admissions::AdmissionApplication
      can :override, Admissions::AdmissionApplication
      can :cancel, Admissions::AdmissionApplication
      can :configuration, Admissions::AdmissionApplication
      can :read_all, Admissions::AdmissionApplication
      can :read_pendencies, Admissions::AdmissionApplication
      can :map_student, Admissions::AdmissionApplication
      can :custom_report, Admissions::AdmissionProcess
    end
    if roles[Role::ROLE_ADMINISTRADOR] || roles[Role::ROLE_COORDENACAO]
      can :manage, ADMISSION_MODELS
    end
    if roles[Role::ROLE_SECRETARIA]
      can :manage, ADMISSION_PROCESS_CONFIG
      can :read, ADMISSION_FORM_CONFIG
      can :manage, ADMISSION_COMMITTEE
      # Só altera o comitê que já existe. A cópia entra na negação pelo nome:
      # duplicate é apelido de update, que ela mantém.
      cannot [:create, :duplicate, :destroy], Admissions::AdmissionCommittee
      # O seletor da linha "Adicionar usuário". A resposta traz só o nome, mas a
      # busca casa também com o e-mail. A leitura de User (lista, ficha, menu)
      # continua fora.
      can :browse, User
      # O seletor de fase do edital e do ranking dele. A configuração das fases
      # (lista, ficha, menu) continua fora.
      can :browse, Admissions::AdmissionPhase
      can [:read, :update], Admissions::AdmissionApplication
      can :read, ADMISSION_FILLED_MODELS
      can [:read, :destroy], ADMISSION_FORM_EVALUATION
      can :manage, ADMISSION_RANKING
      can [:read, :destroy], ADMISSION_RANKING_RESULT
      can :manage, ADMISSION_REPORT
    end
    if roles[Role::ROLE_PROFESSOR]
      can :browse, Admissions::AdmissionProcess
      can :browse, Admissions::AdmissionPhase
      can :browse, Admissions::AdmissionReportConfig

      application_condition = {
        pendencies: {
          user_id: user.id
        }
      }
      can :read_pendencies, Admissions::AdmissionApplication
      can :read, Admissions::AdmissionApplication, application_condition
      can :update, Admissions::AdmissionApplication, application_condition
      # Cinco regras de leitura de FilledForm, uma por dono do formulario
      # (candidatura, carta, avaliacao, resultado de fase, resultado de
      # ranking). A da candidatura ficou comentada de 2024 ate a issue #742: o
      # cancancan da epoca errava o SQL do accessible_by ao combinar as cinco.
      # spec/models/admissions/filled_form_rules_spec.rb cobra as cinco juntas,
      # pelo can? e pelo accessible_by.
      can :read, Admissions::FilledForm,
        admission_application: application_condition
      can :read, Admissions::LetterRequest,
        admission_application: application_condition
      can :read, Admissions::FilledForm, letter_request: {
        admission_application: application_condition
      }
      can :read, Admissions::AdmissionPhaseEvaluation, user: user
      can :read, Admissions::FilledForm, admission_phase_evaluation: {
        user: user
      }
      can :read, Admissions::AdmissionPhaseResult,
        admission_application: application_condition
      can :read, Admissions::FilledForm, admission_phase_result: {
        admission_application: application_condition
      }
      can :read, Admissions::AdmissionRankingResult,
        admission_application: application_condition
      can :read, Admissions::FilledForm, admission_ranking_result: {
        admission_application: application_condition
      }
    end

    cannot :create, Admissions::AdmissionApplication
    cannot [:create, :update, :destroy], Admissions::AdmissionPendency
    cannot [:create, :update, :destroy], ADMISSION_FILLED_MODELS
    cannot [:create, :update], ADMISSION_FORM_EVALUATION

    can :download, Admissions::FilledFormField
    can :manage, ActiveScaffoldWorkaround
  end
end
