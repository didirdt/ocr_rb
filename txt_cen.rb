#!/usr/bin/env ruby

require 'rmagick'
require 'open3'
require 'json'
require 'optparse'
require 'pry'

class AdvancedTextCensor
  def initialize
    @options = {
      case_sensitive: false
    }
  end

  def censor_with_tesseract(image_path, output_path, text_to_censor = nil, regex_pattern = nil)
    begin
      puts "Processing image: #{image_path}"
      
      # Load image
      image = Magick::Image.read(image_path).first
      
      # Perform OCR
      puts "Performing OCR with Tesseract..."
      temp_tiff = "temp_#{Time.now.to_i}.tiff"
      image.write(temp_tiff)
      result = `tesseract "#{temp_tiff}" stdout -c tessedit_create_tsv=1 tsv 2>/dev/null`
      boxes = parse_tesseract_tsv(result)
      File.delete(temp_tiff) if File.exist?(temp_tiff)

      censored_count = 0
      boxes.each do |box|
        text = box[:text]
        next if text.strip.empty?
        
        should_censor = false
        
        if regex_pattern
          regex = Regexp.new(regex_pattern, @options[:case_sensitive] ? nil : Regexp::IGNORECASE)
          should_censor = !regex.match(text).nil?
        elsif text_to_censor
          if @options[:case_sensitive]
            should_censor = text.include?(text_to_censor)
          else
            should_censor = text.downcase.include?(text_to_censor.downcase)
          end
        else
          should_censor = true # Censor all text if no specific text provided
        end
        
        if should_censor
          censor_bounding_box_black(image, box)
          censored_count += 1
          puts "Censored: '#{text}' at (#{box[:left]}, #{box[:top]})"
        end
      end
      
      # Save output image
      image.write(output_path)
      puts "Censored #{censored_count} text regions"
      puts "Censored image saved to: #{output_path}"
      
      true
    rescue => e
      puts "Error: #{e.message}"
      puts e.backtrace
      false
    end
  end

  private

  def parse_tesseract_tsv(tsv_data)
    boxes = []
    lines = tsv_data.split("\n")
    
    # Skip header
    lines[1..-1].each do |line|
      next if line.strip.empty?
      
      columns = line.split("\t")
      next if columns.size < 11
      
      # Tesseract TSV format: level, page_num, block_num, par_num, line_num, word_num, left, top, width, height, conf, text
      boxes << {
        text: columns[11] || '',
        left: columns[6].to_i,
        top: columns[7].to_i,
        width: columns[8].to_i,
        height: columns[9].to_i,
        confidence: columns[10].to_f
      }
    end
    
    boxes
  end

  def censor_bounding_box_black(image, box)
    x = box[:left]
    y = box[:top]
    width = box[:width]
    height = box[:height]

    rect = Magick::Draw.new
    rect.fill('black')
    rect.rectangle(x, y, x + width, y + height)
    rect.draw(image)
  end
end

# Command line interface
if __FILE__ == $0
  options = {}
  text_to_censor = nil
  regex_pattern = nil

  parser = OptionParser.new do |opts|
    opts.banner = "Usage: ruby advanced_text_censor.rb [options] input_image output_image"

    opts.on("--text TEXT", "Specific text to censor") do |text|
      text_to_censor = text
    end

    opts.on("--regex PATTERN", "Regex pattern to match text") do |pattern|
      regex_pattern = pattern
    end

    opts.on("--method METHOD", "Censoring method: black, blur, pixelate") do |method|
      options[:method] = method
    end

    opts.on("--case-sensitive", "Case sensitive matching") do
      options[:case_sensitive] = true
    end

    opts.on("-h", "--help", "Prints this help") do
      puts opts
      exit
    end
  end

  begin
    parser.parse!
  rescue OptionParser::InvalidOption => e
    puts e.message
    puts parser
    exit 1
  end

  if ARGV.length < 2
    puts "Error: Please provide input and output image paths"
    puts parser
    exit 1
  end

  input_image = ARGV[0]
  output_image = ARGV[1]

  unless File.exist?(input_image)
    puts "Error: Input file '#{input_image}' does not exist"
    exit 1
  end

  censor = AdvancedTextCensor.new
  censor.instance_variable_set(:@options, options)
  
  success = censor.censor_with_tesseract(input_image, output_image, text_to_censor, regex_pattern)

  if success
    puts "Text censoring completed successfully!"
  else
    puts "Text censoring failed!"
    exit 1
  end
end