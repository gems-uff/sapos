# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

class Admissions::AdmissionProcess < ActiveRecord::Base
  has_paper_trail

  has_many :admission_applications, dependent: :restrict_with_exception,
    class_name: "Admissions::AdmissionApplication"
  # A fase impede excluir o edital, mas a que sai do formulário dele é apagada:
  # sem o callback, o writer da associação seguiria o dependent e anularia
  # admission_process_id. A fase em uso não sai (phases_in_use_kept): o que a
  # seleção produziu nela aponta para AdmissionPhase, e só aparece pelo edital.
  has_many :phases, dependent: :restrict_with_exception,
    before_remove: :destroy_removed_phase,
    class_name: "Admissions::AdmissionProcessPhase"
  has_many :rankings, dependent: :destroy,
    class_name: "Admissions::AdmissionProcessRanking"

  belongs_to :form_template, optional: false,
    class_name: "Admissions::FormTemplate",  foreign_key: "form_template_id"
  belongs_to :letter_template, optional: true,
    class_name: "Admissions::FormTemplate", foreign_key: "letter_template_id"
  belongs_to :level, optional: true
  belongs_to :enrollment_status, optional: true

  scope :open, -> {
    where("start_date <= :start_date AND end_date >= :end_date", {
      start_date: Date.current, end_date: Date.current
    })
  }

  validates :form_template, presence: true
  validates :letter_template, presence: true, if: :has_letters
  validates :min_letters, numericality: { only_integer: true, greater_than: -1 },
    allow_nil: true
  validates :max_letters, numericality: { only_integer: true, greater_than: -1 },
    allow_nil: true
  validates :name, presence: true
  validates :year, presence: true
  validates :semester,
    presence: true,
    inclusion: { in: YearSemester::SEMESTERS }
  validates :start_date, presence: true
  validates :end_date, presence: true

  validate :end_greater_than_start_date
  validate :max_greater_than_min_letters
  validate :simple_url_is_unique_while_open
  validate :phases_in_use_kept

  def initialize_dup(other)
    super
    self.phases = other.phases.map(&:dup)
    self.rankings = other.rankings.map(&:dup)
  end

  def max_edit_date
    return self.end_date if self.edit_date.nil?
    self.edit_date
  end

  def end_greater_than_start_date
    return if self.start_date.nil? || self.end_date.nil?
    if self.end_date < self.start_date
      self.errors.add(:base, :end_greater_than_start_date)
    end
  end

  def has_letters
    return false if self.min_letters.nil? && self.max_letters.nil?
    return true if self.max_letters.nil?
    self.max_letters.to_i != 0
  end

  def max_greater_than_min_letters
    return if self.min_letters.nil? || self.max_letters.nil?
    minletters = self.min_letters.to_i
    maxletters = self.max_letters.to_i
    if maxletters < minletters
      self.errors.add(:base, :max_greater_than_min_letters)
    end
  end

  def simple_url_is_unique_while_open
    return if self.end_date.nil?
    return if self.end_date < Date.current

    if self.simple_url.to_i.to_s == self.simple_url
      self.errors.add(:simple_url, :simple_url_integer)
    end

    Admissions::AdmissionProcess.where(
      "end_date >= ? and simple_url = ?", Date.current, self.simple_url
    ).each do |other|
      next if other == self
      this_date = self.start_date..self.end_date
      other_date = other.start_date..other.end_date
      if this_date.overlaps?(other_date)
        self.errors.add(:simple_url, :simple_url_collides_in_date_range)
        break
      end
    end
  end

  def is_open?
    self.start_date <= Date.current && self.end_date >= Date.current
  end

  def is_open_to_edit?
    self.start_date <= Date.current && self.max_edit_date >= Date.current
  end

  def admission_applications_count
    self.admission_applications
      .includes(:filled_form)
      .where(filled_form: { is_filled: true }).count
  end

  def year_semester
    "#{self.year}.#{self.semester}"
  end

  def title
    "#{self.name} (#{self.year_semester})"
  end

  def simple_id(closed_behavior: :ignore)
    if self.simple_url.present?
      result = self.simple_url
    else
      result = self.id.to_s
    end
    return result if closed_behavior == :ignore
    return "#{result} (#{
      self.is_open? ? record_i18n_attr("is_open?") :
        record_i18n_attr("is_closed?")
    })" if closed_behavior == :show
    if closed_behavior == :optional_show
      if !self.is_open?
        result += " (#{record_i18n_attr("is_closed?")})"
      end
    end
    result
  end

  def current_phase(options = {})
    date = options[:date]
    date ||= Date.current
    result = nil
    self.phases.order(:order).each do |p|
      if p.start_date.present? && p.start_date <= date
        result = p.admission_phase
      end
    end
    result
  end

  def to_label
    "#{self.title}"
  end

  def check_partial_consolidation_conditions(phase_id, pendencies_in_current)
    i18n_prefix = "active_scaffold.admissions/admission_process.consolidate_phase"
    admission_process_phase = self.phases.where(
      admission_phase_id: phase_id
    ).first
    return if phase_id.nil? || admission_process_phase.partial_consolidation

    if self.end_date >= Date.current
      return I18n.t("#{i18n_prefix}.open_process_error")
    end

    non_consolidate_first_phase = self.admission_applications
      .where(admission_phase_id: nil)
      .non_consolidated
      .ready_for_consolidation(nil).size
    if non_consolidate_first_phase > 0
      return I18n.t(
        "#{i18n_prefix}.non_consolidated_error",
        count: non_consolidate_first_phase,
        phase_name: "Candidatura"
      )
    end

    self.phases.order(:order).each do |p|
      if p.admission_phase_id == phase_id
        if pendencies_in_current > 0
          return I18n.t(
            "#{i18n_prefix}.pendencies_in_current_error",
            count: pendencies_in_current,
            phase_name: p.admission_phase.name
          )
        end
        return
      end
      non_consolidate_in_phase = self.admission_applications
        .where(admission_phase_id: p.admission_phase_id)
        .non_consolidated
        .size
      if non_consolidate_in_phase > 0
        return I18n.t(
          "#{i18n_prefix}.non_consolidated_error",
          count: non_consolidate_in_phase,
          phase_name: p.admission_phase.name
        )
      end
    end
  end

  private
    def destroy_removed_phase(process_phase)
      return unless process_phase.persisted?

      process_phase.destroy!
      (@removed_phases ||= []) << process_phase
    end

    # A candidatura que está numa fase fora do edital não consolida, não desfaz
    # a consolidação e não abre para a equipe; a que já passou pela fase perde de
    # vista o parecer e o resultado dela, na edição e nos relatórios. A
    # conferência espera a validação, com o envio inteiro aplicado, porque a fase
    # pode sair de uma linha e entrar em outra. A recusa desfaz a transação que
    # apagou a linha, e ela volta à associação para o formulário a mostrar.
    def phases_in_use_kept
      links = association(:phases).target
      kept = links.reject(&:destroyed?).map(&:admission_phase_id)
      replaced = links.select { |link| link.persisted? && link.admission_phase_id_changed? }
      gone = (@removed_phases.to_a + replaced).group_by(&:admission_phase_id_in_database).except(*kept)
      gone.each do |phase_id, gone_links|
        uses = phase_uses(phase_id)
        next if uses.empty?

        name = Admissions::AdmissionPhase.find(phase_id).name
        uses.each { |error, count| errors.add(:base, error, count: count, phase: name) }
        links.concat(gone_links - links)
      end
    end

    # Quantas candidaturas deste edital estão na fase, e quantas das outras têm
    # parecer ou resultado preenchido nela, pela mensagem que cabe a cada caso.
    def phase_uses(phase_id)
      inside = admission_applications.where(admission_phase_id: phase_id).ids
      evaluated = [Admissions::AdmissionPhaseEvaluation, Admissions::AdmissionPhaseResult].flat_map do |model|
        model.joins(:filled_form).where(
          admission_phase_id: phase_id, admission_application_id: admission_applications.select(:id),
          filled_form: { is_filled: true }
        ).pluck(:admission_application_id)
      end
      { phase_with_applications: inside.size, phase_with_evaluations: (evaluated.uniq - inside).size }
        .select { |_error, count| count > 0 }
    end
end
