require "http/server"
require "mime"
require "file_utils"

module Beryl
  VERSION = "0.1.0"

  class FileServer
    getter host : String
    getter port : Int32
    getter root_dir : String

    def initialize(@host : String, @port : Int32, @root_dir : String = ".")
      @root_dir = File.expand_path(@root_dir)
      unless Dir.exists?(@root_dir)
        raise "Directory '#{@root_dir}' does not exist"
      end
    end

    def start
      server = HTTP::Server.new do |context|
        handle_request(context)
      end

      begin
        address = server.bind_tcp(@host, @port)
        puts "Beryl File Server v#{VERSION}"
        puts "Serving directory: #{@root_dir}"
        puts "Listening on http://#{address}"
        puts "Press Ctrl+C to stop"

        server.listen
      rescue ex : Socket::BindError
        puts "Error: Cannot bind to #{@host}:#{@port} - #{ex.message}"
        exit 1
      rescue ex : Exception
        puts "Error starting server: #{ex.message}"
        exit 1
      end
    end

    private def handle_request(context)
      request_path = context.request.path

      if request_path.includes?("..") || request_path.includes?("~")
        send_error(context, 400, "Bad Request")
        return
      end

      clean_path = request_path.starts_with?("/") ? request_path[1..] : request_path
      file_path = File.join(@root_dir, clean_path)

      if clean_path.empty? || Dir.exists?(file_path)
        if clean_path.empty?
          file_path = @root_dir
        end

        index_path = File.join(file_path, "index.html")
        if File.exists?(index_path) && File.file?(index_path)
          serve_file(context, index_path)
        else
          serve_directory_listing(context, file_path, request_path)
        end
        return
      end

      if File.exists?(file_path) && File.file?(file_path)
        serve_file(context, file_path)
      else
        send_error(context, 404, "File Not Found")
      end
    rescue ex : Exception
      puts "Error handling request #{context.request.path}: #{ex.message}"
      send_error(context, 500, "Internal Server Error")
    end

    private def serve_file(context, file_path : String)
      begin
        content_type = MIME.from_filename(file_path) || "application/octet-stream"
        context.response.content_type = content_type

        file_size = File.size(file_path)
        context.response.content_length = file_size

        context.response.headers["Accept-Ranges"] = "bytes"
        context.response.headers["Cache-Control"] = "public, max-age=3600"

        File.open(file_path, "rb") do |file|
          IO.copy(file, context.response)
        end

        puts "#{Time.local} - #{context.request.method} #{context.request.path} - 200 (#{file_size} bytes)"
      rescue ex : File::NotFoundError
        send_error(context, 404, "File Not Found")
      rescue ex : File::AccessDeniedError
        send_error(context, 403, "Access Denied")
      rescue ex : Exception
        puts "Error serving file #{file_path}: #{ex.message}"
        send_error(context, 500, "Internal Server Error")
      end
    end

    private def serve_directory_listing(context, dir_path : String, request_path : String)
      begin
        context.response.content_type = "text/html; charset=utf-8"

        table_rows = String.build do |str|
          unless request_path == "/" || request_path.empty?
            parent_path = File.dirname(request_path)
            parent_path = "/" if parent_path == "."
            str << %(
              <tr>
                <td><a href="#{parent_path}" class="file-link dir-link">
                  <svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                    <path d="M19 14l-7-7m0 0l-7 7m7-7v18"/>
                  </svg>
                  ../</a></td>
                <td class="size">-</td>
                <td class="date">-</td>
              </tr>
            )
          end

          Dir.entries(dir_path).sort!.each do |entry|
            next if entry.starts_with?(".")

            entry_path = File.join(dir_path, entry)
            relative_path = request_path.ends_with?("/") ? "#{request_path}#{entry}" : "#{request_path}/#{entry}"
            mtime = File.info(entry_path).modification_time.to_s("%Y-%m-%d %H:%M")

            if Dir.exists?(entry_path)
              str << %(
                <tr>
                  <td><a href="#{relative_path}" class="file-link dir-link">
                    <svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                      <path d="M22 19a2 2 0 01-2 2H4a2 2 0 01-2-2V5a2 2 0 012-2l5 0 2 3h9a2 2 0 012 2z"/>
                    </svg>
                    #{HTML.escape(entry)}/</a></td>
                  <td class="size">-</td>
                  <td class="date">#{mtime}</td>
                </tr>
              )
            else
              size_str = format_file_size(File.size(entry_path))
              str << %(
                <tr>
                  <td><a href="#{relative_path}" class="file-link">
                    <svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                      <path d="M14 2H6a2 2 0 00-2 2v16a2 2 0 002 2h12a2 2 0 002-2V8z"/>
                      <polyline points="14,2 14,8 20,8"/>
                    </svg>
                    #{HTML.escape(entry)}</a></td>
                  <td class="size">#{size_str}</td>
                  <td class="date">#{mtime}</td>
                </tr>
              )
            end
          end
        end

        title = request_path == "/" ? "Root Directory" : File.basename(request_path)

        html = <<-HTML
        <!DOCTYPE html>
        <html><head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>#{HTML.escape(request_path)} - Beryl</title>
        <style>
        :root {
          --bg-primary: #ffffff;
          --bg-secondary: #fbf8fcff;
          --bg-hover: #f6f1f9ff;
          --text-primary: #311e3bff;
          --text-secondary: #88648bff;
          --text-muted: #b394b8ff;
          --border: #e8e2f0ff;
          --accent: #9f3bf6ff;
          --accent-hover: #9225ebff;
          --folder: #f50bbeff;
          --shadow: 0 1px 3px 0 rgba(0, 0, 0, 0.1);
        }
        @media (prefers-color-scheme: dark) {
          :root {
            --bg-primary: #200f2aff;
            --bg-secondary: #391e3bff;
            --bg-hover: #463355ff;
            --text-primary: #f7f1f9ff;
            --text-secondary: #dccbe1ff;
            --text-muted: #a794b8ff;
            --border: #483355ff;
            --accent: #c960faff;
            --accent-hover: #953bf6ff;
            --folder: #fb24ccff;
            --shadow: 0 1px 3px 0 rgba(0, 0, 0, 0.3);
          }
        }
        * { box-sizing: border-box; }
        body {
          font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, 'Helvetica Neue', Arial, sans-serif;
          margin: 0; padding: 0;
          background: var(--bg-primary);
          color: var(--text-primary);
          line-height: 1.6;
        }
        .container {
          max-width: 1200px;
          margin: 0 auto;
          padding: 2rem;
        }
        .header {
          margin-bottom: 2rem;
          padding-bottom: 1rem;
          border-bottom: 2px solid var(--border);
        }
        .title {
          font-size: 1.875rem;
          font-weight: 600;
          color: var(--text-primary);
          margin: 0 0 0.5rem 0;
          display: flex;
          align-items: center;
          gap: 0.5rem;
        }
        .breadcrumb {
          color: var(--text-secondary);
          font-size: 0.9rem;
        }
        .table-container {
          background: var(--bg-secondary);
          border-radius: 12px;
          overflow: hidden;
          box-shadow: var(--shadow);
          border: 1px solid var(--border);
        }
        table {
          width: 100%;
          border-collapse: collapse;
        }
        th {
          background: var(--bg-secondary);
          color: var(--text-secondary);
          font-weight: 600;
          text-align: left;
          padding: 1rem;
          font-size: 0.875rem;
          text-transform: uppercase;
          letter-spacing: 0.05em;
          border-bottom: 1px solid var(--border);
        }
        td {
          padding: 0.75rem 1rem;
          border-bottom: 1px solid var(--border);
          background: var(--bg-primary);
        }
        tr:hover td {
          background: var(--bg-hover);
        }
        tr:last-child td {
          border-bottom: none;
        }
        .file-link {
          text-decoration: none;
          color: var(--text-primary);
          display: flex;
          align-items: center;
          gap: 0.5rem;
          font-weight: 500;
          transition: color 0.2s;
        }
        .file-link:hover {
          color: var(--accent-hover);
        }
        .dir-link {
          color: var(--folder);
        }
        .dir-link:hover {
          color: var(--folder);
          opacity: 0.8;
        }
        .icon {
          width: 16px;
          height: 16px;
          flex-shrink: 0;
        }
        .size, .date {
          color: var(--text-muted);
          font-size: 0.875rem;
        }
        .footer {
          margin-top: 2rem;
          padding-top: 1rem;
          border-top: 1px solid var(--border);
          text-align: center;
          color: var(--text-muted);
          font-size: 0.875rem;
        }
        @media (max-width: 768px) {
          .container { padding: 1rem; }
          .title { font-size: 1.5rem; }
          th, td { padding: 0.5rem; }
          .size, .date { display: none; }
        }
        </style>
        </head><body>
        <div class="container">
          <div class="header">
            <h1 class="title">
              <svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                <path d="M22 19a2 2 0 01-2 2H4a2 2 0 01-2-2V5a2 2 0 012-2l5 0 2 3h9a2 2 0 012 2z"/>
              </svg>
              #{HTML.escape(title)}
            </h1>
            <div class="breadcrumb">#{HTML.escape(@root_dir)}</div>
          </div>
          <div class="table-container">
            <table>
              <thead>
                <tr><th>Name</th><th class="size">Size</th><th class="date">Modified</th></tr>
              </thead>
              <tbody>
                #{table_rows}
              </tbody>
            </table>
          </div>
          <div class="footer">
            Powered by <strong>Beryl File Server</strong> v#{VERSION}
          </div>
        </div>
        </body></html>
        HTML

        context.response.print(html)
        puts "#{Time.local} - #{context.request.method} #{context.request.path} - 200 (directory listing)"
      rescue ex : Exception
        puts "Error listing directory #{dir_path}: #{ex.message}"
        send_error(context, 500, "Internal Server Error")
      end
    end

    private def format_file_size(size : Int64) : String
      return "0 B" if size == 0

      units = ["B", "KB", "MB", "GB", "TB"]
      unit_index = 0
      size_float = size.to_f

      while size_float >= 1024.0 && unit_index < units.size - 1
        size_float /= 1024.0
        unit_index += 1
      end

      if unit_index == 0
        "#{size_float.to_i} #{units[unit_index]}"
      else
        "#{size_float.round(1)} #{units[unit_index]}"
      end
    end

    private def send_error(context, status_code : Int32, message : String)
      context.response.status_code = status_code
      context.response.content_type = "text/html; charset=utf-8"

      html = <<-HTML
      <!DOCTYPE html>
      <html><head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>#{status_code} #{message} - Beryl</title>
      <style>
      :root {
        --bg-primary: #ffffff;
        --text-primary: #391e3bff;
        --text-secondary: #84648bff;
        --border: #ece2f0ff;
        --error: #ef4444;
      }
      @media (prefers-color-scheme: dark) {
        :root {
          --bg-primary: #260f2aff;
          --text-primary: #f8f1f9ff;
          --text-secondary: #e1cbe0ff;
          --border: #493355ff;
          --error: #f87171;
        }
      }
      body {
        font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
        margin: 0; padding: 2rem;
        background: var(--bg-primary);
        color: var(--text-primary);
        text-align: center;
      }
      h1 { color: var(--error); font-size: 2rem; margin-bottom: 1rem; }
      p { color: var(--text-secondary); margin: 1rem 0; }
      .footer { margin-top: 2rem; padding-top: 1rem; border-top: 1px solid var(--border); color: var(--text-secondary); font-size: 0.875rem; }
      </style>
      </head><body>
      <h1>#{status_code} #{message}</h1>
      <p>The requested resource could not be found or accessed.</p>
      <div class="footer">Powered by <strong>Beryl File Server</strong> v#{VERSION}</div>
      </body></html>
      HTML

      context.response.print(html)
      puts "#{Time.local} - #{context.request.method} #{context.request.path} - #{status_code}"
    end
  end

  class Main
    def main(args : Array(String))
      host = "127.0.0.1"
      port = 9595
      root_dir = "."

      case args.size
      when 0
      when 1
        if args[0] == "--help" || args[0] == "-h"
          show_usage
          exit 0
        else
          root_dir = args[0]
        end
      when 2
        host = args[0]
        begin
          port = args[1].to_i
        rescue ArgumentError
          puts "Error: Invalid port number '#{args[1]}'"
          exit 1
        end
      when 3
        host = args[0]
        begin
          port = args[1].to_i
        rescue ArgumentError
          puts "Error: Invalid port number '#{args[1]}'"
          exit 1
        end
        root_dir = args[2]
      else
        puts "Error: Too many arguments"
        show_usage
        exit 1
      end

      if port < 1 || port > 65535
        puts "Error: Port must be between 1 and 65535"
        exit 1
      end

      begin
        server = FileServer.new(host, port, root_dir)

        Signal::INT.trap do
          puts "\nShutting down server..."
          exit 0
        end

        server.start
      rescue ex : Exception
        puts "Error: #{ex.message}"
        exit 1
      end
    end

    private def show_usage
      puts "Beryl File Server v#{VERSION}"
      puts ""
      puts "Usage:"
      puts "  beryl [directory]                - Serve directory on 127.0.0.1:9595"
      puts "  beryl <host> <port>              - Serve current directory"
      puts "  beryl <host> <port> <directory>  - Serve specific directory"
      puts ""
      puts "Options:"
      puts "  -h, --help                       - Show this help"
      puts ""
      puts "Examples:"
      puts "  beryl                            - Serve current directory on localhost:9595"
      puts "  beryl ./public                   - Serve ./public directory"
      puts "  beryl 0.0.0.0 8080               - Serve on all interfaces, port 8080"
      puts "  beryl 0.0.0.0 8080 ./dist        - Serve ./dist on all interfaces, port 8080"
    end
  end
end

main = Beryl::Main.new
main.main(ARGV)
