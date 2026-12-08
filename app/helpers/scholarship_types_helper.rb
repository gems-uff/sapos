# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

module ScholarshipTypesHelper
  def scholarship_type_scholarship_type_values_show_column(record, options)
    values = record.scholarship_type_values.includes(:level)
      .sort_by { |v| [v.level.name.to_s, v.start_date] }
    return "-" if values.empty?

    body = ""
    values.each_with_index do |v, i|
      tr_class = (i + 1).even? ? "even-record" : ""
      valor = number_to_currency(v.value, unit: "R$", separator: ",", delimiter: ".", format: "%u %n")
      body += "<tr class=\"record #{tr_class}\">
                <td>#{h(v.level.name)}</td>
                <td>#{h(valor)}</td>
                <td>#{date_br(v.start_date)}</td>
                <td>#{date_br(v.end_date)}</td>
              </tr>"
    end

    resp =
      "<table class=\"showtable listed-records-table\">
        <thead>
          <tr>
            <th>#{I18n.t("activerecord.attributes.scholarship_type_value.level")}</th>
            <th>#{I18n.t("activerecord.attributes.scholarship_type_value.value")}</th>
            <th>#{I18n.t("activerecord.attributes.scholarship_type_value.start_date")}</th>
            <th>#{I18n.t("activerecord.attributes.scholarship_type_value.end_date")}</th>
          </tr>
        </thead>
        <tbody class=\"records\">
        #{body}
        </tbody>
      </table>"
    resp.html_safe
  end
end
