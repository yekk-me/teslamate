defmodule TeslaMate.Locations do
  @moduledoc """
  The Locations context.
  """

  require Logger

  import Ecto.Query, warn: false
  import TeslaMate.CustomExpressions

  alias __MODULE__.{Address, Geocoder, GeoFence}
  alias TeslaMate.Log.{Drive, ChargingProcess}
  alias TeslaMate.Settings.GlobalSettings
  alias TeslaMate.{Repo, Settings}

  ## Address

  def create_address(attrs \\ %{}) do
    %Address{}
    |> Address.changeset(attrs)
    |> Repo.insert()
  end

  def update_address(%Address{} = address, attrs) do
    address
    |> Address.changeset(attrs)
    |> Repo.update()
  end

  @geocoder (case Mix.env() do
               :test -> GeocoderMock
               _ -> Geocoder
             end)

  @default_address_cache_radius_m 50.0

  def find_address(%{latitude: lat, longitude: lng}) do
    case find_nearby_address(lat, lng, Geocoder.provider()) do
      %Address{} = address ->
        {:ok, address}

      nil ->
        %GlobalSettings{language: lang} = Settings.get_global_settings!()

        case @geocoder.reverse_lookup(lat, lng, lang) do
          {:ok, %{osm_id: id, osm_type: type} = attrs} ->
            case Repo.get_by(Address, osm_id: id, osm_type: type) do
              %Address{} = address -> {:ok, address}
              nil -> create_address(attrs)
            end

          {:error, reason} ->
            {:error, reason}
        end
    end
  end

  defp find_nearby_address(lat, lng, provider) do
    radius = address_cache_radius_m()

    with true <- radius > 0,
         {:ok, lat_f} <- coord_to_float(lat),
         {:ok, lng_f} <- coord_to_float(lng),
         true <- lat_f >= -90.0 and lat_f <= 90.0 and lng_f >= -180.0 and lng_f <= 180.0 do
      Address
      |> where([a], a.osm_type != "unknown")
      |> where([a], not is_nil(a.name) or not is_nil(a.road) or not is_nil(a.city))
      |> filter_address_provider(provider)
      |> where(
        [a],
        fragment(
          "earth_box(ll_to_earth(?::float8, ?::float8), ?::float8) @> ll_to_earth(?, ?) AND earth_distance(ll_to_earth(?::float8, ?::float8), ll_to_earth(?, ?)) < ?::float8",
          ^lat_f,
          ^lng_f,
          ^radius,
          a.latitude,
          a.longitude,
          ^lat_f,
          ^lng_f,
          a.latitude,
          a.longitude,
          ^radius
        )
      )
      |> order_by(
        [a],
        asc:
          fragment(
            "earth_distance(ll_to_earth(?::float8, ?::float8), ll_to_earth(?, ?))",
            ^lat_f,
            ^lng_f,
            a.latitude,
            a.longitude
          )
      )
      |> limit(1)
      |> Repo.one()
    else
      _ -> nil
    end
  end

  defp filter_address_provider(query, :amap) do
    where(
      query,
      [a],
      fragment(
        "jsonb_exists(?, 'addressComponent') AND NOT jsonb_exists(?, 'location')",
        a.raw,
        a.raw
      )
    )
  end

  defp filter_address_provider(query, :baidu) do
    where(
      query,
      [a],
      fragment(
        "jsonb_exists(?, 'addressComponent') AND jsonb_exists(?, 'location')",
        a.raw,
        a.raw
      )
    )
  end

  defp filter_address_provider(query, :google) do
    where(query, [a], fragment("jsonb_exists(?, 'address_components')", a.raw))
  end

  defp filter_address_provider(query, :osm) do
    where(
      query,
      [a],
      fragment(
        "NOT jsonb_exists(?, 'addressComponent') AND NOT jsonb_exists(?, 'address_components')",
        a.raw,
        a.raw
      )
    )
  end

  defp address_cache_radius_m do
    case System.get_env("TESLAMATE_ADDRESS_CACHE_RADIUS_M") do
      nil ->
        @default_address_cache_radius_m

      raw ->
        case Float.parse(String.trim(raw)) do
          {val, ""} when val >= 0 -> val
          _ -> @default_address_cache_radius_m
        end
    end
  end

  defp coord_to_float(%Decimal{} = d), do: {:ok, Decimal.to_float(d)}
  defp coord_to_float(v) when is_float(v), do: {:ok, v}
  defp coord_to_float(v) when is_integer(v), do: {:ok, v * 1.0}

  defp coord_to_float(v) when is_binary(v) do
    case Float.parse(String.trim(v)) do
      {f, ""} -> {:ok, f}
      _ -> :error
    end
  end

  defp coord_to_float(_), do: :error

  def refresh_addresses(lang) do
    Address
    |> Repo.all()
    |> Enum.chunk_every(50)
    |> Enum.with_index()
    |> Enum.each(fn {addresses, i} ->
      if i > 0, do: Process.sleep(1500)

      {:ok, attrs} = @geocoder.details(addresses, lang)

      addresses
      |> merge_addresses(attrs)
      |> Enum.each(fn
        {%Address{osm_type: "unknown"}, _attrs} ->
          :ignore

        {%Address{} = address, attrs} when is_map(attrs) ->
          attrs =
            Map.take(attrs, [
              :city,
              :country,
              :county,
              :display_name,
              :neighbourhood,
              :state,
              :state_district
            ])

          {:ok, _} = update_address(address, attrs)

        {%Address{osm_id: id, osm_type: type} = address, nil} ->
          case Geocoder.reverse_lookup(address.latitude, address.longitude, lang) do
            {:ok, %{osm_id: ^id, osm_type: ^type} = attrs} ->
              attrs =
                Map.take(attrs, [
                  :city,
                  :country,
                  :county,
                  :display_name,
                  :neighbourhood,
                  :state,
                  :state_district
                ])

              {:ok, _} = update_address(address, attrs)

            {:ok, attrs} ->
              Logger.warning("""
              Address does not match! Skipping …

                osm_id: #{id} -> #{attrs[:osm_id]}
                osm_type: #{type} -> #{attrs[:osm_type]}

              """)
          end

          Process.sleep(1500)
      end)
    end)
  rescue
    e in MatchError ->
      Logger.error(Exception.format(:error, e, __STACKTRACE__))
      {:error, with({:error, reason} <- e.term, do: reason)}
  end

  defp merge_addresses(addresses, attrs) do
    addresses =
      Enum.reduce(addresses, %{}, fn %Address{osm_id: id, osm_type: type} = address, acc ->
        Map.put(acc, {type, id}, {address, nil})
      end)

    attrs
    |> Enum.reduce(addresses, fn %{osm_id: id, osm_type: type} = attrs, acc ->
      Map.update!(acc, {type, id}, fn {address, nil} -> {address, attrs} end)
    end)
    |> Map.values()
  end

  defp apply_geofence(%GeoFence{latitude: lat, longitude: lng, radius: r}, opts \\ []) do
    except_id = Keyword.get(opts, :except) || -1
    args = [lat, lng, r, except_id]

    q = fn module, geofence_field, position_field ->
      """
        UPDATE #{module.__schema__(:source)} m
        SET #{geofence_field} = (
          SELECT id
          FROM geofences g
          WHERE
            earth_box(ll_to_earth(g.latitude, g.longitude), g.radius) @> ll_to_earth(p.latitude, p.longitude) AND
            earth_distance(ll_to_earth(g.latitude, g.longitude), ll_to_earth(latitude, p.longitude)) < g.radius AND
            g.id != $4
          ORDER BY
            earth_distance(ll_to_earth(g.latitude, g.longitude), ll_to_earth(latitude, p.longitude)) ASC
          LIMIT 1
        )
        FROM positions p
        WHERE
          m.#{position_field} = p.id AND
          earth_box(ll_to_earth($1::numeric, $2::numeric), $3) @> ll_to_earth(p.latitude, p.longitude) AND
          earth_distance(ll_to_earth($1::numeric, $2::numeric), ll_to_earth(latitude, p.longitude)) < $3
      """
    end

    Drive |> q.(:start_geofence_id, :start_position_id) |> Repo.query!(args)
    Drive |> q.(:end_geofence_id, :end_position_id) |> Repo.query!(args)
    ChargingProcess |> q.(:geofence_id, :position_id) |> Repo.query!(args)

    :ok
  end

  ## GeoFence

  def list_geofences do
    GeoFence
    |> order_by([g], fragment("? COLLATE \"C\" ASC", g.name))
    |> Repo.all()
  end

  def get_geofence!(id) do
    Repo.get!(GeoFence, id)
  end

  def find_geofence(%{latitude: _, longitude: _} = point) do
    GeoFence
    |> select([:id, :name])
    |> where([geofence], within_geofence?(point, geofence, :left))
    |> order_by([geofence], asc: distance(geofence, point))
    |> limit(1)
    |> Repo.one()
  end

  def create_geofence(attrs) do
    Repo.transaction(fn ->
      with {:ok, geofence} <- %GeoFence{} |> GeoFence.changeset(attrs) |> Repo.insert(),
           :ok <- apply_geofence(geofence) do
        geofence
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  def update_geofence(%GeoFence{id: id} = geofence, attrs) do
    Repo.transaction(fn ->
      with :ok <- apply_geofence(geofence, except: id),
           {:ok, geofence} <- geofence |> GeoFence.changeset(attrs) |> Repo.update(),
           :ok <- apply_geofence(geofence) do
        geofence
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  def delete_geofence(%GeoFence{id: id} = geofence) do
    Repo.transaction(fn ->
      with :ok <- apply_geofence(geofence, except: id),
           {:ok, geofence} <- Repo.delete(geofence) do
        geofence
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  def change_geofence(%GeoFence{} = geofence, attrs \\ %{}) do
    GeoFence.changeset(geofence, attrs)
  end

  alias TeslaMate.Log.ChargingProcess

  def count_charging_processes_without_costs(%{latitude: _, longitude: _, radius: _} = geofence) do
    Repo.one(
      from c in ChargingProcess,
        select: count(),
        join: p in assoc(c, :position),
        where: is_nil(c.cost) and within_geofence?(p, geofence, :right)
    )
  end

  def calculate_charge_costs(%GeoFence{id: id}) do
    query = """
    UPDATE charging_processes cp
    SET cost = (
      SELECT
        CASE WHEN g.session_fee IS NULL AND g.cost_per_unit IS NULL THEN
               NULL
             WHEN g.billing_type = 'per_kwh' THEN
               COALESCE(g.session_fee, 0) +
               COALESCE(g.cost_per_unit * GREATEST(c.charge_energy_used, c.charge_energy_added), 0)
             WHEN g.billing_type = 'per_minute' THEN
               COALESCE(g.session_fee, 0) +
               COALESCE(g.cost_per_unit * c.duration_min, 0)
        END
      FROM charging_processes c
      JOIN geofences g ON g.id = c.geofence_id
      WHERE cp.id = c.id
    )
    WHERE cp.geofence_id = $1 AND cp.cost IS NULL;
    """

    with {:ok, %Postgrex.Result{num_rows: _}} <- Repo.query(query, [id]) do
      :ok
    end
  end
end
